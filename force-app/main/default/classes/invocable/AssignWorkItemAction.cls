/**
 * @description Flow action: assign or unassign work items. All requests go to
 * WorkItemBulkService in one call. Any error fails the whole call with
 * "[CODE] message (request n)".
 */
public with sharing class AssignWorkItemAction {
  /** @description One assignment. */
  public class Request {
    /** @description Item to assign. */
    @InvocableVariable(label='Work Item ID' required=true)
    public Id workItemId;
    /** @description New assignee (an active member); blank unassigns. */
    @InvocableVariable(
      label='Assignee ID'
      description='Active workspace member; leave blank to unassign'
    )
    public Id assigneeId;
  }

  /** @description The assigned item. */
  public class Result {
    /** @description Item ID. */
    @InvocableVariable(label='Work Item ID')
    public Id workItemId;
    /** @description Assignee, or null. */
    @InvocableVariable(label='Assignee ID')
    public Id assigneeId;
  }

  /**
   * @description Assigns the items.
   * @param requests assignments
   * @return one result per request, in order
   */
  @InvocableMethod(
    label='PMIMP: Assign Work Item'
    description='Assigns work items to a workspace member, or unassigns them.'
    category='PMIMP'
  )
  public static List<Result> assignItems(List<Request> requests) {
    try {
      List<ItemInput> inputs = new List<ItemInput>();
      for (Request request : requests) {
        ItemInput input = new ItemInput();
        input.id = request.workItemId;
        input.assigneeId = request.assigneeId;
        inputs.add(input);
      }
      List<Result> results = new List<Result>();
      for (
        WorkItemDto item : WorkItemBulkService.instance.assignItems(inputs)
      ) {
        Result result = new Result();
        result.workItemId = item.id;
        result.assigneeId = item.assigneeId;
        results.add(result);
      }
      return results;
    } catch (Exception e) {
      throw InvocableErrors.toActionException('AssignWorkItemAction', e);
    }
  }
}
