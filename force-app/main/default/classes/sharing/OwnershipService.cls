/**
 * @description Ownership and membership cleanup after a member leaves:
 * <ul>
 *   <li>records owned by a removed member move to the workspace owner</li>
 *   <li>a deactivated Salesforce user is removed from every workspace</li>
 * </ul>
 * {@code without sharing} and SYSTEM_MODE by design (decision 1.7, rule 5): cleanup must
 * reach every workspace and record, whoever's action started it. Callers are queueables
 * started by triggers, never user input directly.
 */
public without sharing class OwnershipService {
  /**
   * @description Service instance; tests may replace it with a stub.
   */
  @TestVisible
  public static OwnershipService instance {
    get {
      if (instance == null) {
        instance = new OwnershipService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Which of these members are removed.
   * @param memberIds members
   * @return IDs of the members with Status Removed
   */
  public Set<Id> removedMembers(Set<Id> memberIds) {
    return new Map<Id, Workspace_Member__c>(
        [
          SELECT Id
          FROM Workspace_Member__c
          WHERE
            Id IN :memberIds
            AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_REMOVED
          WITH SYSTEM_MODE
        ]
      )
      .keySet();
  }

  /**
   * @description Gives the Work Items that removed members own in their workspace to the
   * workspace owner, in pages of {@code pageSize} ordered by ID.
   * @param memberIds removed members (others are ignored)
   * @param pageSize maximum Work Items to look at
   * @param afterId cursor: only Work Items with a greater ID (null to start)
   * @return cursor for the next page, or null when done
   */
  public Id reassignOwnedRecords(
    Set<Id> memberIds,
    Integer pageSize,
    Id afterId
  ) {
    Map<String, Id> ownerByWorkspaceAndUser = new Map<String, Id>();
    Set<Id> workspaceIds = new Set<Id>();
    Set<Id> userIds = new Set<Id>();
    for (Workspace_Member__c member : [
      SELECT Workspace__c, User__c, Workspace__r.OwnerId
      FROM Workspace_Member__c
      WHERE
        Id IN :memberIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_REMOVED
      WITH SYSTEM_MODE
    ]) {
      ownerByWorkspaceAndUser.put(
        member.Workspace__c + ':' + member.User__c,
        member.Workspace__r.OwnerId
      );
      workspaceIds.add(member.Workspace__c);
      userIds.add(member.User__c);
    }
    List<Work_Item__c> page = afterId == null
      ? [
          SELECT Id, Workspace__c, OwnerId
          FROM Work_Item__c
          WHERE Workspace__c IN :workspaceIds AND OwnerId IN :userIds
          WITH SYSTEM_MODE
          ORDER BY Id
          LIMIT :pageSize
        ]
      : [
          SELECT Id, Workspace__c, OwnerId
          FROM Work_Item__c
          WHERE
            Workspace__c IN :workspaceIds
            AND OwnerId IN :userIds
            AND Id > :afterId
          WITH SYSTEM_MODE
          ORDER BY Id
          LIMIT :pageSize
        ];
    List<Work_Item__c> updates = new List<Work_Item__c>();
    for (Work_Item__c item : page) {
      // Only the pair (workspace, removed user): the same user may still be active elsewhere.
      Id newOwner = ownerByWorkspaceAndUser.get(
        item.Workspace__c + ':' + item.OwnerId
      );
      if (newOwner != null) {
        updates.add(new Work_Item__c(Id = item.Id, OwnerId = newOwner));
      }
    }
    Database.update(updates, System.AccessLevel.SYSTEM_MODE);
    return page.size() < pageSize ? null : page[page.size() - 1].Id;
  }

  /**
   * @description Removes these users from every workspace (deactivated users are treated
   * as removed). An active Owner membership is kept: ownership changes only by transfer.
   * @param userIds deactivated users
   * @return Owner memberships that were kept and need a transfer
   */
  public List<Workspace_Member__c> removeMembershipsOfUsers(Set<Id> userIds) {
    List<Workspace_Member__c> keptOwners = new List<Workspace_Member__c>();
    List<Workspace_Member__c> removals = new List<Workspace_Member__c>();
    for (Workspace_Member__c member : [
      SELECT Id, Workspace__c, User__c, Role__c
      FROM Workspace_Member__c
      WHERE
        User__c IN :userIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
      WITH SYSTEM_MODE
    ]) {
      if (member.Role__c == WorkspaceMemberTriggerHandler.ROLE_OWNER) {
        keptOwners.add(member);
      } else {
        removals.add(
          new Workspace_Member__c(
            Id = member.Id,
            Status__c = WorkspaceMemberTriggerHandler.STATUS_REMOVED
          )
        );
      }
    }
    Database.update(removals, System.AccessLevel.SYSTEM_MODE);
    return keptOwners;
  }

  /**
   * @description Which of these users are active members of any workspace.
   * @param userIds users
   * @return users with at least one active membership
   */
  public Set<Id> usersWithActiveMemberships(Set<Id> userIds) {
    Set<Id> result = new Set<Id>();
    for (Workspace_Member__c member : [
      SELECT User__c
      FROM Workspace_Member__c
      WHERE
        User__c IN :userIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
      WITH SYSTEM_MODE
    ]) {
      result.add(member.User__c);
    }
    return result;
  }
}
