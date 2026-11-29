/**
 * @description Workspace isolation through public groups and Apex managed sharing.
 * Each workspace gets three nested groups (Admins ⊂ Editors ⊂ Viewers); records are
 * shared to the groups once, and membership changes only touch GroupMember rows.
 *
 * {@code without sharing} and SYSTEM_MODE by design (HLD/LLD rule 5): group and share
 * maintenance must work whoever triggered it. Callers are trusted framework code
 * (triggers, queueables), never user input directly.
 *
 * Group/GroupMember (setup objects) and Workspace__c/__Share (non-setup) are written in
 * separate methods so callers can run them in separate transactions (no mixed DML).
 */
public without sharing class SharingService {
  /** @description Workspace__c share access for the Admins group. */
  public static final String ADMINS_ACCESS = 'Edit';
  /** @description Workspace__c share access for the Viewers group. */
  public static final String VIEWERS_ACCESS = 'Read';

  /** @description Group suffixes, from most to least privileged. */
  public static final List<String> GROUP_SUFFIXES = new List<String>{
    'Admins',
    'Editors',
    'Viewers'
  };

  private static final Map<String, String> SUFFIX_BY_ROLE = new Map<String, String>{
    'Owner' => 'Admins',
    'Admin' => 'Admins',
    'Member' => 'Editors',
    'Viewer' => 'Viewers'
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
    if (workspaceIds == null || workspaceIds.isEmpty()) {
      return result;
    }
    List<Workspace__c> workspaces = [
      SELECT Id, Name
      FROM Workspace__c
      WHERE Id IN :workspaceIds
      WITH SYSTEM_MODE
    ];
    Map<String, Group> groupByDeveloperName = existingGroups(workspaces);
    insertMissingGroups(workspaces, groupByDeveloperName);
    for (Workspace__c ws : workspaces) {
      result.put(ws.Id, new WorkspaceGroups(ws.Id, groupByDeveloperName));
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
    if (groupsByWorkspace == null || groupsByWorkspace.isEmpty()) {
      return;
    }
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

  // Groups of these workspaces that already exist (rerun after a partial failure).
  private static Map<String, Group> existingGroups(
    List<Workspace__c> workspaces
  ) {
    Set<String> developerNames = new Set<String>();
    for (Workspace__c ws : workspaces) {
      for (String suffix : GROUP_SUFFIXES) {
        developerNames.add(groupDeveloperName(ws.Id, suffix));
      }
    }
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
      for (String suffix : GROUP_SUFFIXES) {
        String developerName = groupDeveloperName(ws.Id, suffix);
        if (!groupByDeveloperName.containsKey(developerName)) {
          Group g = new Group(
            Name = groupLabel(ws.Name, suffix),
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

  // Nesting (Admins in Editors, Editors in Viewers) plus active members by role.
  private static List<GroupMember> desiredGroupMembers(
    Map<Id, WorkspaceGroups> groupsByWorkspace
  ) {
    List<GroupMember> desired = new List<GroupMember>();
    for (WorkspaceGroups groups : groupsByWorkspace.values()) {
      desired.add(
        new GroupMember(
          GroupId = groups.editorsId,
          UserOrGroupId = groups.adminsId
        )
      );
      desired.add(
        new GroupMember(
          GroupId = groups.viewersId,
          UserOrGroupId = groups.editorsId
        )
      );
    }
    Set<Id> workspaceIds = groupsByWorkspace.keySet();
    for (Workspace_Member__c member : [
      SELECT Workspace__c, User__c, Role__c
      FROM Workspace_Member__c
      WHERE
        Workspace__c IN :workspaceIds
        AND Status__c = 'Active'
        AND User__c != NULL
      WITH SYSTEM_MODE
    ]) {
      WorkspaceGroups groups = groupsByWorkspace.get(member.Workspace__c);
      Id groupId = groups.idForSuffix(SUFFIX_BY_ROLE.get(member.Role__c));
      if (groupId != null) {
        desired.add(
          new GroupMember(GroupId = groupId, UserOrGroupId = member.User__c)
        );
      }
    }
    return desired;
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
      existing.add(gm.GroupId + ':' + gm.UserOrGroupId);
    }
    List<GroupMember> toInsert = new List<GroupMember>();
    for (GroupMember gm : desired) {
      if (existing.add(gm.GroupId + ':' + gm.UserOrGroupId)) {
        toInsert.add(gm);
      }
    }
    Database.insert(toInsert, System.AccessLevel.SYSTEM_MODE);
  }

  private static String groupLabel(String workspaceName, String suffix) {
    return 'PMIMP ' + workspaceName.abbreviate(25) + ' ' + suffix;
  }

  /**
   * @description Unique developer name of a workspace group, e.g. PMIMP_a01..._Admins.
   * @param workspaceId workspace
   * @param suffix Admins, Editors or Viewers
   * @return developer name
   */
  public static String groupDeveloperName(Id workspaceId, String suffix) {
    return 'PMIMP_' + workspaceId + '_' + suffix;
  }

  /**
   * @description The three public groups of one workspace.
   */
  public class WorkspaceGroups {
    /** @description Workspace the groups belong to. */
    public Id workspaceId { get; private set; }
    /** @description Admins group (Owner and Admins). */
    public Id adminsId { get; private set; }
    /** @description Editors group (Members; contains Admins). */
    public Id editorsId { get; private set; }
    /** @description Viewers group (Viewers; contains Editors). */
    public Id viewersId { get; private set; }

    /**
     * @description Collects a workspace's groups by developer name.
     * @param workspaceId workspace
     * @param groupByDeveloperName groups with IDs
     */
    public WorkspaceGroups(
      Id workspaceId,
      Map<String, Group> groupByDeveloperName
    ) {
      this.workspaceId = workspaceId;
      this.adminsId = groupByDeveloperName.get(
          groupDeveloperName(workspaceId, 'Admins')
        )
        .Id;
      this.editorsId = groupByDeveloperName.get(
          groupDeveloperName(workspaceId, 'Editors')
        )
        .Id;
      this.viewersId = groupByDeveloperName.get(
          groupDeveloperName(workspaceId, 'Viewers')
        )
        .Id;
    }

    /**
     * @description Group ID for a suffix (Admins, Editors, Viewers).
     * @param suffix group suffix
     * @return group ID or null
     */
    public Id idForSuffix(String suffix) {
      switch on suffix {
        when 'Admins' {
          return adminsId;
        }
        when 'Editors' {
          return editorsId;
        }
        when 'Viewers' {
          return viewersId;
        }
        when else {
          return null;
        }
      }
    }
  }
}
