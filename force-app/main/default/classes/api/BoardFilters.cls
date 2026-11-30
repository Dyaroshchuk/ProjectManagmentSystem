/**
 * @description Board filters sent by the LWC board and the REST API.
 */
// Aura input classes need { get; set; } properties, so the Boolean setter is unavoidable.
@SuppressWarnings('PMD.AvoidBooleanMethodParameters')
public with sharing class BoardFilters {
  /** @description Only items assigned to this user. */
  @AuraEnabled
  public Id assigneeId { get; set; }
  /** @description Only the caller's items (wins over assigneeId). */
  @AuraEnabled
  public Boolean mineOnly { get; set; }
}
