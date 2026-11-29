/**
 * @description Invariants of Work_Item__c. For now (task 1.8) the sharing basics: the
 * workspace is copied from the project, and new items are shared with the workspace
 * groups (Edit to Editors, Read to Viewers). Task 2.7 adds defaults, validation, keys,
 * positions and the archive cascade.
 */
public with sharing class WorkItemTriggerHandler extends TriggerHandler {
  /**
   * @description Denormalizes Workspace__c from the project.
   * @param newRecords new items
   */
  public override void beforeInsert(List<SObject> newRecords) {
    Set<Id> projectIds = new Set<Id>();
    for (Work_Item__c item : (List<Work_Item__c>) newRecords) {
      projectIds.add(item.Project__c);
    }
    // SYSTEM_MODE: an invariant; the Workspace field is not editable by users.
    Map<Id, Project__c> projects = new Map<Id, Project__c>(
      [
        SELECT Id, Workspace__c
        FROM Project__c
        WHERE Id IN :projectIds
        WITH SYSTEM_MODE
      ]
    );
    for (Work_Item__c item : (List<Work_Item__c>) newRecords) {
      Project__c project = projects.get(item.Project__c);
      if (project != null) {
        item.Workspace__c = project.Workspace__c;
      }
    }
  }

  /**
   * @description Shares new items with the workspace groups.
   * @param newMap new items
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    SharingService.instance.shareWithWorkspaceGroups(
      newMap.values(),
      SharingService.WORK_ITEM_ACCESS
    );
  }
}
