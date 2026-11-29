/**
 * @description Invariants of Workspace__c that hold however a workspace is created (UI,
 * REST, Data Loader): its OwnerId becomes the Owner member, and its groups and shares are
 * set up asynchronously ({@link GroupSyncQueueable}).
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
   * @description Requires a name.
   * @param newRecords updated workspaces
   * @param oldMap previous versions
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    validate((List<Workspace__c>) newRecords);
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
