/**
 * @description Read-only rules of {@link WorkItemValidator}:
 * - archived project or workspace: no new items, and no content or archive change on its
 *   items (READ_ONLY_CONTAINER); an owner change (ownership transfer) still passes;
 * - archived item: no content change until it is restored (VALIDATION), except in a
 *   system move.
 */
public with sharing class WorkItemArchiveRules {
  // Fields a user edits; on an archived item none of them may change.
  private static final List<Schema.SObjectField> CONTENT = new List<Schema.SObjectField>{
    Work_Item__c.Title__c,
    Work_Item__c.Description__c,
    Work_Item__c.Status_Key__c,
    Work_Item__c.Assignee__c,
    Work_Item__c.Priority__c,
    Work_Item__c.Due_At__c,
    Work_Item__c.Parent__c,
    Work_Item__c.Position__c
  };

  /**
   * @description Adds READ_ONLY_CONTAINER / VALIDATION errors to the item.
   * @param item new values
   * @param old old values, null on insert
   * @param context loaded projects
   * @return false when the item may not be written (skip the other rules)
   */
  public static Boolean check(
    Work_Item__c item,
    Work_Item__c old,
    WorkItemValidationContext context
  ) {
    if (inArchivedContainer(item, context) && changesContainer(item, old)) {
      WorkItemValidator.fail(
        item,
        Work_Item__c.Project__c,
        ErrorCodes.format(
          ErrorCodes.READ_ONLY_CONTAINER,
          Label.PMIMP_Error_WorkItem_Container_Read_Only
        )
      );
      return false;
    }
    if (
      staysArchived(item, old) &&
      !WorkItemValidator.systemMove &&
      contentChanged(item, old)
    ) {
      WorkItemValidator.fail(
        item,
        Work_Item__c.Is_Archived__c,
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          Label.PMIMP_Error_WorkItem_Archived_Read_Only
        )
      );
      return false;
    }
    return true;
  }

  private static Boolean inArchivedContainer(
    Work_Item__c item,
    WorkItemValidationContext context
  ) {
    Project__c project = context.project(item.Project__c);
    return project != null &&
      (project.Is_Archived__c || project.Workspace__r.Is_Archived__c);
  }

  // A new item, a content change, or archiving/restoring the item.
  private static Boolean changesContainer(Work_Item__c item, Work_Item__c old) {
    return old == null ||
      contentChanged(item, old) ||
      WorkItemValidator.changed(item, old, Work_Item__c.Is_Archived__c);
  }

  private static Boolean staysArchived(Work_Item__c item, Work_Item__c old) {
    return old != null && old.Is_Archived__c && item.Is_Archived__c;
  }

  private static Boolean contentChanged(Work_Item__c item, Work_Item__c old) {
    for (Schema.SObjectField field : CONTENT) {
      if (WorkItemValidator.changed(item, old, field)) {
        return true;
      }
    }
    return false;
  }
}
