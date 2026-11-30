/**
 * @description Flow action: create work items (or subtasks). All requests of a Flow run go
 * to WorkItemBulkService in one call, so 200 records are one bulk insert. Any error fails
 * the whole call with "[CODE] message (request n)".
 */
public with sharing class CreateWorkItemAction {
  /** @description One item to create. */
  public class Request {
    /** @description Project (or give a parent). */
    @InvocableVariable(
      label='Project ID'
      description='Project of the new item; optional for a subtask'
    )
    public Id projectId;
    /** @description Parent for a subtask. */
    @InvocableVariable(
      label='Parent Item ID'
      description='Makes the new item a subtask of this item'
    )
    public Id parentId;
    /** @description Title. */
    @InvocableVariable(label='Title' required=true)
    public String title;
    /** @description Description. */
    @InvocableVariable(label='Description')
    public String description;
    /** @description Status key; blank = the workflow's default status. */
    @InvocableVariable(
      label='Status Key'
      description='Workflow status key; blank for the default status'
    )
    public String statusKey;
    /** @description Priority. */
    @InvocableVariable(label='Priority')
    public String priority;
    /** @description Assignee (an active member). */
    @InvocableVariable(label='Assignee ID')
    public Id assigneeId;
    /** @description Due date and time (UTC). */
    @InvocableVariable(label='Due At')
    public Datetime dueAt;
    /** @description Confirms reopening a DONE parent when adding a subtask to it. */
    @InvocableVariable(label='Confirm Parent Reopen')
    public Boolean confirmParentReopen;
  }

  /** @description The created item. */
  public class Result {
    /** @description Item ID. */
    @InvocableVariable(label='Work Item ID')
    public Id workItemId;
    /** @description Key, e.g. PRJ-12. */
    @InvocableVariable(label='Key')
    public String key;
  }

  /**
   * @description Creates the items.
   * @param requests items to create
   * @return one result per request, in order
   */
  @InvocableMethod(
    label='PMIMP: Create Work Item'
    description='Creates work items or subtasks in PMIMP projects.'
    category='PMIMP'
  )
  public static List<Result> createItems(List<Request> requests) {
    try {
      List<ItemInput> inputs = new List<ItemInput>();
      for (Request request : requests) {
        inputs.add(
          (ItemInput) JSON.deserialize(JSON.serialize(request), ItemInput.class)
        );
      }
      List<Result> results = new List<Result>();
      for (
        WorkItemDto item : WorkItemBulkService.instance.createItems(inputs)
      ) {
        Result result = new Result();
        result.workItemId = item.id;
        result.key = item.key;
        results.add(result);
      }
      return results;
    } catch (Exception e) {
      throw InvocableErrors.toActionException('CreateWorkItemAction', e);
    }
  }
}
