/**
 * @description Invariants of Work_Item__c. So far: the workspace is copied from the project
 * (task 1.8), the status category follows the project's workflow (task 2.3), new items get
 * their key from {@link KeyService} (task 2.5), and new items are shared with the workspace
 * groups (Edit to Editors, Read to Viewers). Task 2.7 adds defaults, validation, positions
 * and the archive cascade.
 */
public with sharing class WorkItemTriggerHandler extends TriggerHandler {
  /**
   * @description Denormalizes Workspace__c, syncs the category and assigns keys. A key
   * conflict (projects locked) fails every item with [CONFLICT].
   * @param newRecords new items
   */
  public override void beforeInsert(List<SObject> newRecords) {
    List<Work_Item__c> items = (List<Work_Item__c>) newRecords;
    Set<Id> projectIds = projectIdsOf(items);
    // SYSTEM_MODE: an invariant; the Workspace field is not editable by users.
    Map<Id, Project__c> projects = new Map<Id, Project__c>(
      [
        SELECT Id, Workspace__c
        FROM Project__c
        WHERE Id IN :projectIds
        WITH SYSTEM_MODE
      ]
    );
    for (Work_Item__c item : items) {
      Project__c project = projects.get(item.Project__c);
      if (project != null) {
        item.Workspace__c = project.Workspace__c;
      }
    }
    syncCategories(items, projectIds);
    try {
      KeyService.instance.assignKeys(items);
    } catch (PmimpException e) {
      for (Work_Item__c item : items) {
        item.addError(ErrorCodes.format(e.getCode(), e.getMessage()));
      }
    }
  }

  /**
   * @description Re-derives the category on every save, so a workflow change reaches items
   * by just saving them (WorkflowService, StatusRemapBatch).
   * @param newRecords items after the change
   * @param oldMap items before the change
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    List<Work_Item__c> items = (List<Work_Item__c>) newRecords;
    syncCategories(items, projectIdsOf(items));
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

  // Status_Category__c = the category of Status_Key__c in the project's workflow. Unknown
  // keys are left alone; task 2.6 rejects them.
  private static void syncCategories(
    List<Work_Item__c> items,
    Set<Id> projectIds
  ) {
    Map<Id, WorkflowDefinition> definitions = WorkflowDefinitions.forProjects(
      projectIds
    );
    for (Work_Item__c item : items) {
      WorkflowDefinition definition = definitions.get(item.Project__c);
      String category = definition?.getCategory(item.Status_Key__c);
      if (category != null) {
        item.Status_Category__c = category;
      }
    }
  }

  private static Set<Id> projectIdsOf(List<Work_Item__c> items) {
    Set<Id> projectIds = new Set<Id>();
    for (Work_Item__c item : items) {
      projectIds.add(item.Project__c);
    }
    return projectIds;
  }
}
