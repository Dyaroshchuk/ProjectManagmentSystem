/**
 * @description Workspace isolation through public groups and Apex managed sharing: reads
 * and writes Group, GroupMember, Workspace__c and its shares. Group rules (names, nesting,
 * role -> group) live in {@link WorkspaceGroups}.
 *
 * {@code without sharing} and SYSTEM_MODE by design (HLD/LLD rule 5): group and share
 * maintenance must work whoever triggered it. Callers are trusted framework code
 * (triggers, queueables, services after their role checks), never user input directly.
 *
 * Group/GroupMember (setup objects) and Workspace__c/__Share (non-setup) are written in
 * separate methods so callers can run them in separate transactions (no mixed DML).
 *
 * The class-level cyclomatic total is suppressed: it adds up many small methods (the
 * largest is 6) that belong together as the only place that writes groups and shares.
 */
@SuppressWarnings('PMD.CyclomaticComplexity')
public without sharing class SharingService {
  /** @description Workspace__c share access for the Admins group. */
  public static final String ADMINS_ACCESS = 'Edit';
  /** @description Workspace__c share access for the Viewers group. */
  public static final String VIEWERS_ACCESS = 'Read';
  /** @description Work_Item__c access per group (HLD/LLD section 6). */
  public static final Map<String, String> WORK_ITEM_ACCESS = new Map<String, String>{
    'Editors' => 'Edit',
    'Viewers' => 'Read'
  };
  /** @description Activity_Log__c access per group (HLD/LLD section 6). */
  public static final Map<String, String> ACTIVITY_LOG_ACCESS = new Map<String, String>{
    'Viewers' => 'Read'
  };

  /**
   * @description Service instance; tests may replace it with a stub.
   */
  @TestVisible
  public static SharingService instance {
    get {
      if (instance == null) {
        instance = new SharingService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Creates (or reuses) the three groups of each workspace, nests them and
   * adds every active member to the group of their role. Setup-object DML only.
   * Idempotent: existing groups and memberships are reused.
   * @param workspaceIds workspaces to set up
   * @return groups per workspace
   */
  public Map<Id, WorkspaceGroups> createWorkspaceGroups(Set<Id> workspaceIds) {
    Map<Id, WorkspaceGroups> result = new Map<Id, WorkspaceGroups>();
    if (workspaceIds.isEmpty()) {
      return result;
    }
    Map<Id, Workspace__c> workspaces = new Map<Id, Workspace__c>(
      [
        SELECT Id, Name
        FROM Workspace__c
        WHERE Id IN :workspaceIds
        WITH SYSTEM_MODE
      ]
    );
    Map<String, Group> groupByDeveloperName = existingGroups(
      workspaces.keySet()
    );
    insertMissingGroups(workspaces.values(), groupByDeveloperName);
    for (Id workspaceId : workspaces.keySet()) {
      result.put(
        workspaceId,
        new WorkspaceGroups(workspaceId, groupByDeveloperName)
      );
    }
    insertMissingGroupMembers(desiredGroupMembers(result));
    return result;
  }

  /**
   * @description Stores the group IDs on the workspaces and shares each workspace with its
   * groups (Edit to Admins, Read to Viewers). Non-setup DML only.
   * @param groupsByWorkspace groups per workspace, from {@link #createWorkspaceGroups(Set<Id>)}
   */
  public void applyWorkspaceGroups(Map<Id, WorkspaceGroups> groupsByWorkspace) {
    List<Workspace__c> updates = new List<Workspace__c>();
    List<Workspace__Share> shares = new List<Workspace__Share>();
    for (WorkspaceGroups groups : groupsByWorkspace.values()) {
      updates.add(
        new Workspace__c(
          Id = groups.workspaceId,
          Admins_Group_Id__c = groups.adminsId,
          Editors_Group_Id__c = groups.editorsId,
          Viewers_Group_Id__c = groups.viewersId
        )
      );
      shares.add(share(groups.workspaceId, groups.adminsId, ADMINS_ACCESS));
      shares.add(share(groups.workspaceId, groups.viewersId, VIEWERS_ACCESS));
    }
    Database.update(updates, System.AccessLevel.SYSTEM_MODE);
    Database.insert(shares, System.AccessLevel.SYSTEM_MODE);
  }

  /**
   * @description Moves each member into the group of their role and out of their
   * workspace's other two groups; removed members leave all three. Only the member's own
   * workspace groups are touched. Members of workspaces whose groups don't exist yet are
   * skipped (group creation adds them). Setup-object DML only.
   * @param memberIds changed members
   */
  public void syncMemberGroups(Set<Id> memberIds) {
    // Callers (GroupSyncQueueable) never pass an empty set; an empty one just finds nothing.
    List<Workspace_Member__c> members = [
      SELECT Workspace__c, User__c, Role__c, Status__c
      FROM Workspace_Member__c
      WHERE Id IN :memberIds AND User__c != NULL
      WITH SYSTEM_MODE
    ];
    Map<Id, WorkspaceGroups> groupsByWorkspace = completeGroups(members);
    Map<String, GroupMember> currentByKey = currentMemberships(
      members,
      groupsByWorkspace
    );
    List<GroupMember> toInsert = new List<GroupMember>();
    for (GroupMember desired : membershipsFor(members, groupsByWorkspace)) {
      if (currentByKey.remove(key(desired)) == null) {
        toInsert.add(desired);
      }
    }
    // What is left are memberships in a group the member no longer belongs to.
    Database.delete(currentByKey.values(), System.AccessLevel.SYSTEM_MODE);
    Database.insert(toInsert, System.AccessLevel.SYSTEM_MODE);
  }

  /**
   * @description Shares records of a workspace (Work Items, Activity Logs) with the
   * workspace groups once; membership changes then only touch GroupMember rows. Records of
   * workspaces without groups yet are skipped. Non-setup DML only.
   * @param records records with a Workspace__c lookup and a share object
   * @param accessBySuffix access per group suffix, e.g. {@link #WORK_ITEM_ACCESS}
   */
  public void shareWithWorkspaceGroups(
    List<SObject> records,
    Map<String, String> accessBySuffix
  ) {
    Set<Id> workspaceIds = new Set<Id>();
    for (SObject record : records) {
      workspaceIds.add((Id) record.get('Workspace__c'));
    }
    Map<Id, Workspace__c> workspaces = new Map<Id, Workspace__c>(
      [
        SELECT Id, Admins_Group_Id__c, Editors_Group_Id__c, Viewers_Group_Id__c
        FROM Workspace__c
        WHERE Id IN :workspaceIds
        WITH SYSTEM_MODE
      ]
    );
    List<SObject> shares = new List<SObject>();
    for (SObject record : records) {
      shares.addAll(
        WorkspaceGroups.sharesFor(
          record,
          workspaces.get((Id) record.get('Workspace__c')),
          accessBySuffix
        )
      );
    }
    Database.insert(shares, System.AccessLevel.SYSTEM_MODE);
  }

  /**
   * @description Changes workspace owners (system mode: changing OwnerId needs transfer
   * rights the caller's sharing doesn't give). Callers check who may transfer; the
   * Workspace trigger checks the new owner and swaps the member roles.
   * @param newOwnerByWorkspace new owner user per workspace
   */
  public void transferWorkspaceOwnership(Map<Id, Id> newOwnerByWorkspace) {
    List<Workspace__c> updates = new List<Workspace__c>();
    for (Id workspaceId : newOwnerByWorkspace.keySet()) {
      updates.add(
        new Workspace__c(
          Id = workspaceId,
          OwnerId = newOwnerByWorkspace.get(workspaceId)
        )
      );
    }
    Database.update(updates, System.AccessLevel.SYSTEM_MODE);
  }

  // ---- Helpers -----------------------------------------------------------------

  private static Workspace__Share share(
    Id workspaceId,
    Id groupId,
    String access
  ) {
    return new Workspace__Share(
      ParentId = workspaceId,
      UserOrGroupId = groupId,
      AccessLevel = access,
      RowCause = Schema.Workspace__Share.RowCause.Workspace_Access__c
    );
  }

  private static String key(GroupMember gm) {
    return gm.GroupId + ':' + gm.UserOrGroupId;
  }

  // Groups of these workspaces that already exist (rerun after a partial failure).
  private static Map<String, Group> existingGroups(Set<Id> workspaceIds) {
    Set<String> developerNames = WorkspaceGroups.developerNames(workspaceIds);
    Map<String, Group> groupByDeveloperName = new Map<String, Group>();
    for (Group g : [
      SELECT Id, DeveloperName
      FROM Group
      WHERE DeveloperName IN :developerNames
      WITH SYSTEM_MODE
    ]) {
      groupByDeveloperName.put(g.DeveloperName, g);
    }
    return groupByDeveloperName;
  }

  // Creates the groups not in the map yet and adds them to it.
  private static void insertMissingGroups(
    List<Workspace__c> workspaces,
    Map<String, Group> groupByDeveloperName
  ) {
    List<Group> toInsert = new List<Group>();
    for (Workspace__c ws : workspaces) {
      for (String suffix : WorkspaceGroups.SUFFIXES) {
        String developerName = WorkspaceGroups.developerName(ws.Id, suffix);
        if (!groupByDeveloperName.containsKey(developerName)) {
          Group g = new Group(
            Name = WorkspaceGroups.label(ws.Name, suffix),
            DeveloperName = developerName,
            Type = 'Regular',
            DoesIncludeBosses = false
          );
          toInsert.add(g);
          groupByDeveloperName.put(developerName, g);
        }
      }
    }
    Database.insert(toInsert, System.AccessLevel.SYSTEM_MODE);
  }

  // Nesting plus active members by role, for new workspaces.
  private static List<GroupMember> desiredGroupMembers(
    Map<Id, WorkspaceGroups> groupsByWorkspace
  ) {
    List<GroupMember> desired = new List<GroupMember>();
    for (WorkspaceGroups groups : groupsByWorkspace.values()) {
      desired.addAll(groups.nesting());
    }
    Set<Id> workspaceIds = groupsByWorkspace.keySet();
    desired.addAll(
      membershipsFor(
        [
          SELECT Workspace__c, User__c, Role__c, Status__c
          FROM Workspace_Member__c
          WHERE
            Workspace__c IN :workspaceIds
            AND Status__c = 'Active'
            AND User__c != NULL
          WITH SYSTEM_MODE
        ],
        groupsByWorkspace
      )
    );
    return desired;
  }

  // The group membership each member should have (none for removed members or workspaces
  // without groups).
  private static List<GroupMember> membershipsFor(
    List<Workspace_Member__c> members,
    Map<Id, WorkspaceGroups> groupsByWorkspace
  ) {
    List<GroupMember> result = new List<GroupMember>();
    for (Workspace_Member__c member : members) {
      WorkspaceGroups groups = groupsByWorkspace.get(member.Workspace__c);
      GroupMember gm = groups == null ? null : groups.membershipFor(member);
      if (gm != null) {
        result.add(gm);
      }
    }
    return result;
  }

  private static void insertMissingGroupMembers(List<GroupMember> desired) {
    Set<Id> groupIds = new Set<Id>();
    for (GroupMember gm : desired) {
      groupIds.add(gm.GroupId);
    }
    Set<String> existing = new Set<String>();
    for (GroupMember gm : [
      SELECT GroupId, UserOrGroupId
      FROM GroupMember
      WHERE GroupId IN :groupIds
      WITH SYSTEM_MODE
    ]) {
      existing.add(key(gm));
    }
    List<GroupMember> toInsert = new List<GroupMember>();
    for (GroupMember gm : desired) {
      if (existing.add(key(gm))) {
        toInsert.add(gm);
      }
    }
    Database.insert(toInsert, System.AccessLevel.SYSTEM_MODE);
  }

  // Current GroupMember rows of each member's user in their own workspace's groups.
  private static Map<String, GroupMember> currentMemberships(
    List<Workspace_Member__c> members,
    Map<Id, WorkspaceGroups> groupsByWorkspace
  ) {
    Set<String> ownedKeys = new Set<String>();
    Set<Id> groupIds = new Set<Id>();
    Set<Id> userIds = new Set<Id>();
    for (Workspace_Member__c member : members) {
      WorkspaceGroups groups = groupsByWorkspace.get(member.Workspace__c);
      for (Id groupId : groups == null ? new List<Id>() : groups.allIds()) {
        ownedKeys.add(groupId + ':' + member.User__c);
        groupIds.add(groupId);
        userIds.add(member.User__c);
      }
    }
    Map<String, GroupMember> result = new Map<String, GroupMember>();
    for (GroupMember gm : [
      SELECT Id, GroupId, UserOrGroupId
      FROM GroupMember
      WHERE GroupId IN :groupIds AND UserOrGroupId IN :userIds
      WITH SYSTEM_MODE
    ]) {
      if (ownedKeys.contains(key(gm))) {
        result.put(key(gm), gm);
      }
    }
    return result;
  }

  // Groups of the members' workspaces, for workspaces whose three groups exist.
  private static Map<Id, WorkspaceGroups> completeGroups(
    List<Workspace_Member__c> members
  ) {
    Set<Id> workspaceIds = new Set<Id>();
    for (Workspace_Member__c member : members) {
      workspaceIds.add(member.Workspace__c);
    }
    Map<String, Group> groupByDeveloperName = existingGroups(workspaceIds);
    Map<Id, WorkspaceGroups> result = new Map<Id, WorkspaceGroups>();
    for (Id workspaceId : workspaceIds) {
      WorkspaceGroups groups = new WorkspaceGroups(
        workspaceId,
        groupByDeveloperName
      );
      if (groups.isComplete()) {
        result.put(workspaceId, groups);
      }
    }
    return result;
  }
}
