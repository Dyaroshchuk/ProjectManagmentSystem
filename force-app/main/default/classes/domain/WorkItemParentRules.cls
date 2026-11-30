/**
 * @description Parent/subtask rules of {@link WorkItemValidator}: one level only, same
 * project, never under an archived parent. Checked when the parent is set or changed, and
 * when a subtask is restored.
 */
public with sharing class WorkItemParentRules {
  /**
   * @description Adds INVALID_PARENT / PARENT_ARCHIVED errors to the item.
   * @param item new values
   * @param old old values, null on insert
   * @param context loaded parents and subtasks
   */
  public static void check(
    Work_Item__c item,
    Work_Item__c old,
    WorkItemValidationContext context
  ) {
    if (
      item.Parent__c != null &&
      WorkItemValidator.changed(item, old, Work_Item__c.Parent__c)
    ) {
      checkNewParent(item, old, context);
    } else if (isRestore(item, old) && item.Parent__c != null) {
      Work_Item__c parent = context.parent(item.Parent__c);
      if (parent != null && parent.Is_Archived__c) {
        parentArchived(item);
      }
    }
  }

  private static void checkNewParent(
    Work_Item__c item,
    Work_Item__c old,
    WorkItemValidationContext context
  ) {
    Work_Item__c parent = context.parent(item.Parent__c);
    String problem;
    // An item as its own parent never gets here: the platform rejects it first
    // (CIRCULAR_DEPENDENCY).
    if (parent == null) {
      problem = Label.PMIMP_Error_WorkItem_Parent_Not_Found;
    } else if (parent.Project__c != item.Project__c) {
      problem = Label.PMIMP_Error_WorkItem_Parent_Other_Project;
    } else if (parent.Parent__c != null) {
      problem = String.format(
        Label.PMIMP_Error_WorkItem_Parent_Is_Subtask,
        new List<Object>{ parent.Name }
      );
    } else if (old != null && context.hasSubtasks(item.Id)) {
      problem = Label.PMIMP_Error_WorkItem_Has_Subtasks;
    }
    if (problem != null) {
      WorkItemValidator.fail(
        item,
        Work_Item__c.Parent__c,
        ErrorCodes.format(ErrorCodes.INVALID_PARENT, problem)
      );
    } else if (parent.Is_Archived__c) {
      parentArchived(item);
    }
  }

  private static Boolean isRestore(Work_Item__c item, Work_Item__c old) {
    return old != null && old.Is_Archived__c && !item.Is_Archived__c;
  }

  private static void parentArchived(Work_Item__c item) {
    WorkItemValidator.fail(
      item,
      Work_Item__c.Parent__c,
      ErrorCodes.format(
        ErrorCodes.PARENT_ARCHIVED,
        Label.PMIMP_Error_WorkItem_Parent_Archived
      )
    );
  }
}
