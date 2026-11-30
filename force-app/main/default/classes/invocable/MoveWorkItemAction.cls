/**
 * @description Flow action: move work items to a status (bottom of the column). All
 * requests go to WorkItemBulkService in one call. Any error fails the whole call with
 * "[CODE] message (request n)".
 */
public with sharing class MoveWorkItemAction {
  /** @description One move. */
  public class Request {
    /** @description Item to move. */
    @InvocableVariable(label='Work Item ID' required=true)
    public Id workItemId;
    /** @description Target status key. */
    @InvocableVariable(
      label='Status Key'
      required=true
      description='Workflow status key to move to'
    )
    public String statusKey;
    /** @description Confirms reopening a DONE parent when a subtask is reopened. */
    @InvocableVariable(label='Confirm Parent Reopen')
    public Boolean confirmParentReopen;
  }

  /** @description The moved item. */
  public class Result {
    /** @description Item ID. */
    @InvocableVariable(label='Work Item ID')
    public Id workItemId;
    /** @description New status key. */
    @InvocableVariable(label='Status Key')
    public String statusKey;
    /** @description NOT_STARTED, IN_PROGRESS or DONE. */
    @InvocableVariable(label='Status Category')
    public String statusCategory;
  }

  /**
   * @description Moves the items.
   * @param requests moves
   * @return one result per request, in order
   */
  @InvocableMethod(
    label='PMIMP: Move Work Item'
    description='Moves work items to another workflow status.'
    category='PMIMP'
  )
  public static List<Result> moveItems(List<Request> requests) {
    try {
      List<MoveRequest> moves = new List<MoveRequest>();
      for (Request request : requests) {
        MoveRequest move = new MoveRequest();
        move.itemId = request.workItemId;
        move.statusKey = request.statusKey;
        move.confirmParentReopen = request.confirmParentReopen;
        moves.add(move);
      }
      List<Result> results = new List<Result>();
      for (WorkItemDto item : WorkItemBulkService.instance.moveItems(moves)) {
        Result result = new Result();
        result.workItemId = item.id;
        result.statusKey = item.statusKey;
        result.statusCategory = item.statusCategory;
        results.add(result);
      }
      return results;
    } catch (Exception e) {
      throw InvocableErrors.toActionException('MoveWorkItemAction', e);
    }
  }
}
