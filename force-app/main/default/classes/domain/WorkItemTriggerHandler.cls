/**
 * @description Invariants of Work_Item__c, in the order the design gives:
 * - before insert: workspace from the project, default status, category, stamps (reporter,
 *   status/completion/archive times), bottom position, validation, parent-reopen check,
 *   key ({@link KeyService});
 * - before update: category, stamps, bottom position on a status change, validation,
 *   parent-reopen check;
 * - before delete: refused (soft delete only; the bypass permission skips this handler);
 * - after insert: sharing with the workspace groups, parent reopen;
 * - after update: archive/restore cascade to subtasks, parent reopen.
 */
public with sharing class WorkItemTriggerHandler extends TriggerHandler {
  /**
   * @description Defaults, stamps, validation and keys for new items. A key conflict
   * (projects locked) fails every item with [CONFLICT].
   * @param newRecords new items
   */
  public override void beforeInsert(List<SObject> newRecords) {
    List<Work_Item__c> items = (List<Work_Item__c>) newRecords;
    Set<Id> projectIds = projectIdsOf(items);
    copyWorkspaces(items, projectIds);
    Map<Id, WorkflowDefinition> definitions = WorkflowDefinitions.forProjects(
      projectIds
    );
    for (Work_Item__c item : items) {
      WorkflowDefinition definition = definitions.get(item.Project__c);
      if (String.isBlank(item.Status_Key__c) && definition != null) {
        item.Status_Key__c = definition.getDefaultStatus();
      }
    }
    syncCategories(items, projectIds);
    WorkItemStamps.onInsert(items);
    WorkItemPositions.placeAtBottom(items, null);
    WorkItemValidator.validateInsert(items);
    ParentReopen.check(items, null);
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
   * by just saving them (WorkflowService, StatusRemapBatch); stamps and validates.
   * @param newRecords items after the change
   * @param oldMap items before the change
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    List<Work_Item__c> items = (List<Work_Item__c>) newRecords;
    syncCategories(items, projectIdsOf(items));
    WorkItemStamps.onUpdate(items, oldMap);
    WorkItemPositions.placeAtBottom(items, oldMap);
    WorkItemValidator.validateUpdate(items, oldMap);
    ParentReopen.check(items, oldMap);
  }

  /**
   * @description Work items are archived, never deleted (only with the bypass permission,
   * which skips this handler).
   * @param oldMap items to delete
   */
  public override void beforeDelete(Map<Id, SObject> oldMap) {
    for (SObject item : oldMap.values()) {
      item.addError(
        ErrorCodes.format(
          ErrorCodes.FORBIDDEN,
          Label.PMIMP_Error_WorkItem_Delete
        )
      );
    }
  }

  /**
   * @description Shares new items with the workspace groups; reopens DONE parents of new
   * open subtasks.
   * @param newMap new items
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    ActivityPublisher.instance.publishChanges(newMap.values(), null);
    SharingService.instance.shareWithWorkspaceGroups(
      newMap.values(),
      SharingService.WORK_ITEM_ACCESS
    );
    ParentReopen.reopen((List<Work_Item__c>) newMap.values(), null);
  }

  /**
   * @description Cascades archive/restore to subtasks; reopens DONE parents of reopened
   * subtasks.
   * @param newMap items after the change
   * @param oldMap items before the change
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    ActivityPublisher.instance.publishChanges(newMap.values(), oldMap);
    WorkItemArchiveCascade.cascade(newMap, oldMap);
    ParentReopen.reopen((List<Work_Item__c>) newMap.values(), oldMap);
  }

  // SYSTEM_MODE: an invariant; the Workspace field is not editable by users.
  private static void copyWorkspaces(
    List<Work_Item__c> items,
    Set<Id> projectIds
  ) {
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
  }

  // Status_Category__c = the category of Status_Key__c in the project's workflow. Unknown
  // keys are left alone; WorkItemValidator rejects them.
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
