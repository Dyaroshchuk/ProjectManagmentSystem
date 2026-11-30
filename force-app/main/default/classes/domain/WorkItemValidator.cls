/**
 * @description Rules every work item save must satisfy, whatever the channel (rule 1).
 * Errors are {@code [CODE] message} on the field ({@link ErrorCodes}):
 * - READ_ONLY_CONTAINER: the project or workspace is archived;
 * - VALIDATION: project and title required; Project/Workspace/key immutable; status in the workflow;
 *   archived items read-only; assignee an active member;
 * - INVALID_TRANSITION: the workflow doesn't allow the status change;
 * - INVALID_PARENT: parent missing, in another project, or a subtask; an item with
 *   subtasks can't become a subtask;
 * - PARENT_ARCHIVED: a subtask added to, or restored under, an archived parent;
 * - OPEN_SUBTASKS: a parent moving into DONE while active subtasks aren't DONE.
 *
 * System moves (status remap after a workflow change; parent reopen in task 2.7) set
 * {@link #systemMove}: they skip the transition check and the archived read-only rule.
 */
public with sharing class WorkItemValidator {
  /** @description True while trusted code saves a system move; reset it in a finally. */
  public static Boolean systemMove = false;

  private static final List<Schema.SObjectField> IMMUTABLE = new List<Schema.SObjectField>{
    Work_Item__c.Project__c,
    Work_Item__c.Workspace__c,
    Work_Item__c.Name,
    Work_Item__c.Item_Number__c,
    Work_Item__c.Unique_Key__c
  };

  private final WorkItemValidationContext context;

  private WorkItemValidator(WorkItemValidationContext context) {
    this.context = context;
  }

  /**
   * @description Validates new items (after defaults, workspace and category are set).
   * @param items new items
   */
  public static void validateInsert(List<Work_Item__c> items) {
    WorkItemValidator validator = new WorkItemValidator(
      new WorkItemValidationContext(items, null)
    );
    for (Work_Item__c item : items) {
      validator.validate(item, null);
    }
  }

  /**
   * @description Validates changed items (after the category sync).
   * @param items items after the change
   * @param oldMap items before the change
   */
  public static void validateUpdate(
    List<Work_Item__c> items,
    Map<Id, SObject> oldMap
  ) {
    WorkItemValidator validator = new WorkItemValidator(
      new WorkItemValidationContext(items, oldMap)
    );
    for (Work_Item__c item : items) {
      validator.validate(item, (Work_Item__c) oldMap.get(item.Id));
    }
  }

  private void validate(Work_Item__c item, Work_Item__c old) {
    if (item.Project__c == null) {
      fail(
        item,
        Work_Item__c.Project__c,
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          Label.PMIMP_Error_WorkItem_Project_Required
        )
      );
      return;
    }
    if (String.isBlank(item.Title__c)) {
      fail(
        item,
        Work_Item__c.Title__c,
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          Label.PMIMP_Error_WorkItem_Title_Required
        )
      );
    }
    if (old != null && !checkImmutable(item, old)) {
      return;
    }
    if (!WorkItemArchiveRules.check(item, old, context)) {
      return;
    }
    checkStatus(item, old);
    WorkItemParentRules.check(item, old, context);
    checkAssignee(item, old);
    checkOpenSubtasks(item, old);
  }

  private static Boolean checkImmutable(Work_Item__c item, Work_Item__c old) {
    Boolean ok = true;
    for (Schema.SObjectField field : IMMUTABLE) {
      if (changed(item, old, field)) {
        fail(
          item,
          field,
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            String.format(
              Label.PMIMP_Error_WorkItem_Immutable,
              new List<Object>{ field.getDescribe().getLabel() }
            )
          )
        );
        ok = false;
      }
    }
    return ok;
  }

  private void checkStatus(Work_Item__c item, Work_Item__c old) {
    WorkflowDefinition definition = context.definition(item.Project__c);
    if (definition == null || !changed(item, old, Work_Item__c.Status_Key__c)) {
      return;
    }
    if (definition.getStatus(item.Status_Key__c) == null) {
      fail(
        item,
        Work_Item__c.Status_Key__c,
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          String.format(
            Label.PMIMP_Error_WorkItem_Status_Unknown,
            new List<Object>{ item.Status_Key__c }
          )
        )
      );
    } else if (
      old != null &&
      !systemMove &&
      !definition.isTransitionAllowed(old.Status_Key__c, item.Status_Key__c)
    ) {
      fail(
        item,
        Work_Item__c.Status_Key__c,
        ErrorCodes.format(
          ErrorCodes.INVALID_TRANSITION,
          String.format(
            Label.PMIMP_Error_WorkItem_Invalid_Transition,
            new List<Object>{ old.Status_Key__c, item.Status_Key__c }
          )
        )
      );
    }
  }

  private void checkAssignee(Work_Item__c item, Work_Item__c old) {
    if (
      item.Assignee__c != null &&
      changed(item, old, Work_Item__c.Assignee__c) &&
      !context.isActiveMember(item.Workspace__c, item.Assignee__c)
    ) {
      fail(
        item,
        Work_Item__c.Assignee__c,
        ErrorCodes.format(
          ErrorCodes.VALIDATION,
          Label.PMIMP_Error_WorkItem_Assignee_Not_Member
        )
      );
    }
  }

  private void checkOpenSubtasks(Work_Item__c item, Work_Item__c old) {
    if (
      old != null &&
      item.Status_Category__c == WorkflowDefinition.DONE &&
      old.Status_Category__c != WorkflowDefinition.DONE &&
      context.openSubtasks(item.Id) > 0
    ) {
      fail(
        item,
        Work_Item__c.Status_Key__c,
        ErrorCodes.format(
          ErrorCodes.OPEN_SUBTASKS,
          String.format(
            Label.PMIMP_Error_WorkItem_Open_Subtasks,
            new List<Object>{ item.Status_Key__c }
          )
        )
      );
    }
  }

  /**
   * @description Whether a field differs from its old value (case-sensitive); always true
   * on insert.
   * @param item new values
   * @param old old values, null on insert
   * @param field field
   * @return true when changed
   */
  public static Boolean changed(
    Work_Item__c item,
    Work_Item__c old,
    Schema.SObjectField field
  ) {
    if (old == null) {
      return true;
    }
    Object now = item.get(field);
    Object before = old.get(field);
    if (now instanceof String && before instanceof String) {
      return !((String) now).equals((String) before); // Apex == ignores case
    }
    return now != before;
  }

  /**
   * @description Adds a coded error to a field.
   * @param item item
   * @param field field the error is about
   * @param codedMessage {@code [CODE] message} from {@link ErrorCodes#format}
   */
  public static void fail(
    Work_Item__c item,
    Schema.SObjectField field,
    String codedMessage
  ) {
    item.addError(field, codedMessage);
  }
}
