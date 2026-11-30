/**
 * @description Move a card (POST /v1/work-items/{id}/move, drag and drop): new status and
 * place in one command. The place is given by the neighbours the client saw: the item that
 * will be above (afterItemId) and below (beforeItemId); both null = bottom of the column.
 */
// Aura input classes need { get; set; } properties, so the Boolean setter is unavoidable.
@SuppressWarnings('PMD.AvoidBooleanMethodParameters')
public with sharing class MoveRequest {
  /** @description Item to move. */
  @AuraEnabled
  public Id itemId { get; set; }
  /** @description Target status; null keeps the current one (reorder). */
  @AuraEnabled
  public String statusKey { get; set; }
  /** @description Item that will be directly above, or null for the top. */
  @AuraEnabled
  public Id afterItemId { get; set; }
  /** @description Item that will be directly below, or null for the bottom. */
  @AuraEnabled
  public Id beforeItemId { get; set; }
  /** @description WorkItemDto.lastModifiedAt the client saw; a newer save is a CONFLICT. */
  @AuraEnabled
  public Datetime lastModifiedAt { get; set; }
  /** @description Confirms that a DONE parent may reopen (else CONFIRMATION_REQUIRED). */
  @AuraEnabled
  public Boolean confirmParentReopen { get; set; }
}
