/**
 * @description Validation rules of Workspace_Member__c, called by
 * {@link WorkspaceMemberTriggerHandler} before insert and update. Errors use the
 * {@code [CODE] message} convention.
 *
 * Single Owner: once the DML is applied, a workspace touched by it must have exactly one
 * active Owner. Counts are queried in SYSTEM_MODE because an invariant must see every
 * member, not only those visible to the running user.
 */
public with sharing class WorkspaceMemberValidator {
  /**
   * @description User and role are required; flags the others.
   * @param members new versions
   * @return the members that passed
   */
  public static List<Workspace_Member__c> requireUserAndRole(
    List<Workspace_Member__c> members
  ) {
    List<Workspace_Member__c> valid = new List<Workspace_Member__c>();
    for (Workspace_Member__c member : members) {
      Boolean ok = true;
      if (member.User__c == null) {
        member.User__c.addError(
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            System.Label.PMIMP_Error_Member_User_Required
          )
        );
        ok = false;
      }
      if (String.isBlank(member.Role__c)) {
        member.Role__c.addError(
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            System.Label.PMIMP_Error_Member_Role_Required
          )
        );
        ok = false;
      }
      if (ok) {
        valid.add(member);
      }
    }
    return valid;
  }

  /**
   * @description The last Owner can't be removed or demoted ({@code LAST_OWNER}) and a
   * second Owner is refused ({@code VALIDATION}). A transfer that demotes the old Owner
   * and promotes the new one in the same DML passes.
   * @param members new versions
   * @param oldMap previous versions (null on insert)
   */
  public static void enforceSingleOwner(
    List<Workspace_Member__c> members,
    Map<Id, SObject> oldMap
  ) {
    Set<Id> workspaceIds = workspacesWithOwnerChange(members, oldMap);
    if (workspaceIds.isEmpty()) {
      return;
    }
    Map<Id, Integer> owners = ownersOutsideBatch(workspaceIds, members);
    addOwnersInBatch(owners, members);
    for (Workspace_Member__c member : members) {
      flagOwnerViolation(
        member,
        previous(member, oldMap),
        count(owners, member.Workspace__c)
      );
    }
  }

  private static void addOwnersInBatch(
    Map<Id, Integer> owners,
    List<Workspace_Member__c> members
  ) {
    for (Workspace_Member__c member : members) {
      if (isActiveOwner(member)) {
        owners.put(member.Workspace__c, count(owners, member.Workspace__c) + 1);
      }
    }
  }

  // ownerCount = active Owners of the member's workspace once this DML is applied.
  private static void flagOwnerViolation(
    Workspace_Member__c member,
    Workspace_Member__c old,
    Integer ownerCount
  ) {
    if (ownerCount == 0 && isActiveOwner(old)) {
      member.addError(
        ErrorCodes.format(
          ErrorCodes.LAST_OWNER,
          System.Label.PMIMP_Error_Last_Owner
        )
      );
    } else if (ownerCount > 1 && isActiveOwner(member) && !isActiveOwner(old)) {
      member.Role__c.addError(
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          System.Label.PMIMP_Error_Single_Owner
        )
      );
    }
  }

  // Workspaces where a member becomes or stops being the active Owner.
  private static Set<Id> workspacesWithOwnerChange(
    List<Workspace_Member__c> members,
    Map<Id, SObject> oldMap
  ) {
    Set<Id> workspaceIds = new Set<Id>();
    for (Workspace_Member__c member : members) {
      if (isActiveOwner(member) || isActiveOwner(previous(member, oldMap))) {
        workspaceIds.add(member.Workspace__c);
      }
    }
    return workspaceIds;
  }

  // Active Owners per workspace that this DML doesn't touch.
  private static Map<Id, Integer> ownersOutsideBatch(
    Set<Id> workspaceIds,
    List<Workspace_Member__c> members
  ) {
    Set<Id> batchIds = new Set<Id>();
    for (Workspace_Member__c member : members) {
      if (member.Id != null) {
        batchIds.add(member.Id);
      }
    }
    Map<Id, Integer> owners = new Map<Id, Integer>();
    for (AggregateResult row : [
      SELECT Workspace__c ws, COUNT(Id) owners
      FROM Workspace_Member__c
      WHERE
        Workspace__c IN :workspaceIds
        AND Role__c = :WorkspaceMemberTriggerHandler.ROLE_OWNER
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
        AND Id NOT IN :batchIds
      WITH SYSTEM_MODE
      GROUP BY Workspace__c
    ]) {
      owners.put((Id) row.get('ws'), (Integer) row.get('owners'));
    }
    return owners;
  }

  private static Workspace_Member__c previous(
    Workspace_Member__c member,
    Map<Id, SObject> oldMap
  ) {
    return oldMap == null ? null : (Workspace_Member__c) oldMap.get(member.Id);
  }

  private static Integer count(Map<Id, Integer> owners, Id workspaceId) {
    return owners.containsKey(workspaceId) ? owners.get(workspaceId) : 0;
  }

  private static Boolean isActiveOwner(Workspace_Member__c member) {
    return member != null &&
      member.Role__c == WorkspaceMemberTriggerHandler.ROLE_OWNER &&
      member.Status__c == WorkspaceMemberTriggerHandler.STATUS_ACTIVE;
  }
}
