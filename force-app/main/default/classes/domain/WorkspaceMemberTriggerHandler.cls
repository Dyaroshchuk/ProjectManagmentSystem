/**
 * @description Invariants of Workspace_Member__c, whatever the source of the change:
 * <ul>
 *   <li>user and role are required; unique key {@code WorkspaceId:UserId}</li>
 *   <li>status defaults to Active; join/removal times follow the status</li>
 *   <li>exactly one active Owner per workspace ({@link WorkspaceMemberValidator}); ownership
 *       moves only by changing Workspace__c.OwnerId (transfer), which swaps both roles</li>
 *   <li>group membership follows role and status ({@link GroupSyncQueueable}, async)</li>
 * </ul>
 */
public with sharing class WorkspaceMemberTriggerHandler extends TriggerHandler {
  /** @description Role__c value of the workspace owner. */
  public static final String ROLE_OWNER = 'Owner';
  /** @description Role__c value of a workspace admin. */
  public static final String ROLE_ADMIN = 'Admin';
  /** @description Status__c value of an active member. */
  public static final String STATUS_ACTIVE = 'Active';
  /** @description Status__c value of a removed member. */
  public static final String STATUS_REMOVED = 'Removed';

  /**
   * @description Validates and fills key, status and join time; checks the single Owner.
   * @param newRecords new members
   */
  public override void beforeInsert(List<SObject> newRecords) {
    Datetime now = System.now();
    List<Workspace_Member__c> valid = WorkspaceMemberValidator.requireUserAndRole(
      (List<Workspace_Member__c>) newRecords
    );
    for (Workspace_Member__c member : valid) {
      if (member.Status__c == null) {
        member.Status__c = STATUS_ACTIVE;
      }
      if (member.Status__c == STATUS_ACTIVE && member.Joined_At__c == null) {
        member.Joined_At__c = now;
      }
      member.Unique_Key__c = uniqueKey(member);
    }
    WorkspaceMemberValidator.enforceSingleOwner(valid, null);
  }

  /**
   * @description Validates, keeps the key in sync, stamps status changes; checks the
   * single Owner.
   * @param newRecords updated members
   * @param oldMap previous versions
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    Datetime now = System.now();
    List<Workspace_Member__c> valid = WorkspaceMemberValidator.requireUserAndRole(
      (List<Workspace_Member__c>) newRecords
    );
    for (Workspace_Member__c member : valid) {
      stampStatusChange(
        member,
        (Workspace_Member__c) oldMap.get(member.Id),
        now
      );
      member.Unique_Key__c = uniqueKey(member);
    }
    WorkspaceMemberValidator.enforceSingleOwner(valid, oldMap);
  }

  /**
   * @description New members join the group of their role.
   * @param newMap new members
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    ActivityPublisher.instance.publishChanges(newMap.values(), null);
    GroupSyncQueueable.syncMembers(newMap.keySet());
  }

  /**
   * @description Members whose user, role or status changed move groups.
   * @param newMap updated members
   * @param oldMap previous versions
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    ActivityPublisher.instance.publishChanges(newMap.values(), oldMap);
    Set<Id> changed = new Set<Id>();
    for (
      Workspace_Member__c member : (List<Workspace_Member__c>) newMap.values()
    ) {
      Workspace_Member__c old = (Workspace_Member__c) oldMap.get(member.Id);
      if (
        member.Role__c != old.Role__c ||
        member.Status__c != old.Status__c ||
        member.User__c != old.User__c
      ) {
        changed.add(member.Id);
      }
    }
    GroupSyncQueueable.syncMembers(changed);
  }

  /**
   * @description Unique key of a membership.
   * @param member membership with workspace and user
   * @return WorkspaceId:UserId
   */
  public static String uniqueKey(Workspace_Member__c member) {
    return member.Workspace__c + ':' + member.User__c;
  }

  private static void stampStatusChange(
    Workspace_Member__c member,
    Workspace_Member__c old,
    Datetime now
  ) {
    if (member.Status__c == old.Status__c) {
      return;
    }
    if (member.Status__c == STATUS_REMOVED) {
      member.Removed_At__c = now;
    } else if (member.Status__c == STATUS_ACTIVE) {
      member.Joined_At__c = now;
      member.Removed_At__c = null;
    }
  }
}
