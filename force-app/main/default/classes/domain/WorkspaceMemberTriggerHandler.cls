/**
 * @description Invariants of Workspace_Member__c: a user and a role are required, the
 * unique key {@code WorkspaceId:UserId} (one record per user and workspace), status
 * defaults to Active, and join/removal times follow the status.
 * Group membership and the last-Owner rule come with MembershipService (task 1.6).
 */
public with sharing class WorkspaceMemberTriggerHandler extends TriggerHandler {
  /** @description Role__c value of the workspace owner. */
  public static final String ROLE_OWNER = 'Owner';
  /** @description Status__c value of an active member. */
  public static final String STATUS_ACTIVE = 'Active';
  /** @description Status__c value of a removed member. */
  public static final String STATUS_REMOVED = 'Removed';

  /**
   * @description Validates and fills key, status and join time.
   * @param newRecords new members
   */
  public override void beforeInsert(List<SObject> newRecords) {
    Datetime now = System.now();
    for (Workspace_Member__c member : (List<Workspace_Member__c>) newRecords) {
      if (!isValid(member)) {
        continue;
      }
      if (member.Status__c == null) {
        member.Status__c = STATUS_ACTIVE;
      }
      if (member.Status__c == STATUS_ACTIVE && member.Joined_At__c == null) {
        member.Joined_At__c = now;
      }
      member.Unique_Key__c = uniqueKey(member);
    }
  }

  /**
   * @description Validates, keeps the key in sync and stamps status changes.
   * @param newRecords updated members
   * @param oldMap previous versions
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    Datetime now = System.now();
    for (Workspace_Member__c member : (List<Workspace_Member__c>) newRecords) {
      if (!isValid(member)) {
        continue;
      }
      Workspace_Member__c old = (Workspace_Member__c) oldMap.get(member.Id);
      if (member.Status__c != old.Status__c) {
        if (member.Status__c == STATUS_REMOVED) {
          member.Removed_At__c = now;
        } else if (member.Status__c == STATUS_ACTIVE) {
          member.Joined_At__c = now;
          member.Removed_At__c = null;
        }
      }
      member.Unique_Key__c = uniqueKey(member);
    }
  }

  /**
   * @description Unique key of a membership.
   * @param member membership with workspace and user
   * @return WorkspaceId:UserId
   */
  public static String uniqueKey(Workspace_Member__c member) {
    return member.Workspace__c + ':' + member.User__c;
  }

  private static Boolean isValid(Workspace_Member__c member) {
    Boolean valid = true;
    if (member.User__c == null) {
      member.User__c.addError(
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          System.Label.PMIMP_Error_Member_User_Required
        )
      );
      valid = false;
    }
    if (String.isBlank(member.Role__c)) {
      member.Role__c.addError(
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          System.Label.PMIMP_Error_Member_Role_Required
        )
      );
      valid = false;
    }
    return valid;
  }
}
