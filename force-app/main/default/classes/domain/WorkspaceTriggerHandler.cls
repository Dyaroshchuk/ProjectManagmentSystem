/**
 * @description Invariants of Workspace__c that hold however a workspace changes (UI, REST,
 * Data Loader):
 * <ul>
 *   <li>a name is required</li>
 *   <li>OwnerId is the single Owner member: on insert the Owner member is created; on an
 *       owner change the new owner must be an active member, and the roles are swapped
 *       (new owner -> Owner, previous Owner -> Admin) in one update</li>
 *   <li>groups and shares are set up asynchronously ({@link GroupSyncQueueable})</li>
 * </ul>
 */
public with sharing class WorkspaceTriggerHandler extends TriggerHandler {
  /**
   * @description Requires a name.
   * @param newRecords new workspaces
   */
  public override void beforeInsert(List<SObject> newRecords) {
    validate((List<Workspace__c>) newRecords);
  }

  /**
   * @description Requires a name; a new owner must be an active member.
   * @param newRecords updated workspaces
   * @param oldMap previous versions
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    validate((List<Workspace__c>) newRecords);
    Map<Id, Workspace__c> ownerChanged = ownerChanges(newRecords, oldMap);
    if (ownerChanged.isEmpty()) {
      return;
    }
    Set<String> activeKeys = activeMemberKeys(ownerChanged.values());
    for (Workspace__c ws : ownerChanged.values()) {
      if (!activeKeys.contains(ws.Id + ':' + ws.OwnerId)) {
        ws.OwnerId.addError(
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            System.Label.PMIMP_Error_New_Owner_Not_Member
          )
        );
      }
    }
  }

  /**
   * @description Creates the Owner member of each workspace and starts group setup.
   * @param newMap new workspaces
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    List<Workspace_Member__c> owners = new List<Workspace_Member__c>();
    for (Workspace__c ws : (List<Workspace__c>) newMap.values()) {
      owners.add(
        new Workspace_Member__c(
          Workspace__c = ws.Id,
          User__c = ws.OwnerId,
          Role__c = WorkspaceMemberTriggerHandler.ROLE_OWNER,
          Status__c = WorkspaceMemberTriggerHandler.STATUS_ACTIVE
        )
      );
    }
    Database.insert(owners, System.AccessLevel.SYSTEM_MODE);
    GroupSyncQueueable.start(newMap.keySet());
  }

  /**
   * @description After an owner change, swaps the Owner role to the new owner's membership
   * and makes the previous Owner an Admin (one update, so one Owner throughout).
   * @param newMap updated workspaces
   * @param oldMap previous versions
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    Map<Id, Workspace__c> ownerChanged = ownerChanges(newMap.values(), oldMap);
    if (ownerChanged.isEmpty()) {
      return;
    }
    Set<Id> workspaceIds = ownerChanged.keySet();
    List<Workspace_Member__c> updates = new List<Workspace_Member__c>();
    for (Workspace_Member__c member : [
      SELECT Id, Workspace__c, User__c, Role__c
      FROM Workspace_Member__c
      WHERE
        Workspace__c IN :workspaceIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
      WITH SYSTEM_MODE
    ]) {
      Id newOwner = ownerChanged.get(member.Workspace__c).OwnerId;
      if (
        member.User__c == newOwner &&
        member.Role__c != WorkspaceMemberTriggerHandler.ROLE_OWNER
      ) {
        updates.add(
          new Workspace_Member__c(
            Id = member.Id,
            Role__c = WorkspaceMemberTriggerHandler.ROLE_OWNER
          )
        );
      } else if (
        member.User__c != newOwner &&
        member.Role__c == WorkspaceMemberTriggerHandler.ROLE_OWNER
      ) {
        updates.add(
          new Workspace_Member__c(
            Id = member.Id,
            Role__c = WorkspaceMemberTriggerHandler.ROLE_ADMIN
          )
        );
      }
    }
    Database.update(updates, System.AccessLevel.SYSTEM_MODE);
  }

  private static Map<Id, Workspace__c> ownerChanges(
    List<SObject> records,
    Map<Id, SObject> oldMap
  ) {
    Map<Id, Workspace__c> changed = new Map<Id, Workspace__c>();
    for (Workspace__c ws : (List<Workspace__c>) records) {
      if (ws.OwnerId != ((Workspace__c) oldMap.get(ws.Id)).OwnerId) {
        changed.put(ws.Id, ws);
      }
    }
    return changed;
  }

  // WorkspaceId:UserId of the new owners' active memberships (system mode: an invariant
  // must see every member).
  private static Set<String> activeMemberKeys(List<Workspace__c> workspaces) {
    Set<Id> workspaceIds = new Set<Id>();
    Set<Id> userIds = new Set<Id>();
    for (Workspace__c ws : workspaces) {
      workspaceIds.add(ws.Id);
      userIds.add(ws.OwnerId);
    }
    Set<String> keys = new Set<String>();
    for (Workspace_Member__c member : [
      SELECT Workspace__c, User__c
      FROM Workspace_Member__c
      WHERE
        Workspace__c IN :workspaceIds
        AND User__c IN :userIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
      WITH SYSTEM_MODE
    ]) {
      keys.add(member.Workspace__c + ':' + member.User__c);
    }
    return keys;
  }

  private static void validate(List<Workspace__c> workspaces) {
    for (Workspace__c ws : workspaces) {
      if (String.isBlank(ws.Name)) {
        ws.Name.addError(
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            System.Label.PMIMP_Error_Workspace_Name_Required
          )
        );
      }
    }
  }
}
