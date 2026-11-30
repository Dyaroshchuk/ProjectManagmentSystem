/**
 * @description LWC entry points for work item commands. Thin (rule 4): delegates to
 * {@link WorkItemService} and turns errors into the {@link ErrorDto} payload.
 */
public with sharing class WorkItemController {
  /**
   * @description Moves a card (drag and drop, "Move to...").
   * @param request item, target status, neighbours, last seen change, reopen confirmation
   * @return the moved item
   */
  @AuraEnabled
  public static WorkItemDto moveItem(MoveRequest request) {
    try {
      return WorkItemService.instance.move(request);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }
}
