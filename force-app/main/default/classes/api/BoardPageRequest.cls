/**
 * @description "Load more" for one board column.
 */
public with sharing class BoardPageRequest {
  /** @description Project. */
  @AuraEnabled
  public Id projectId { get; set; }
  /** @description Column (status key). */
  @AuraEnabled
  public String statusKey { get; set; }
  /** @description Same filters as the board. */
  @AuraEnabled
  public BoardFilters filters { get; set; }
  /** @description BoardColumnDto.nextCursor or BoardPageDto.nextCursor. */
  @AuraEnabled
  public String cursor { get; set; }
  /** @description Items per page (default 50, at most 200). */
  @AuraEnabled
  public Integer pageSize { get; set; }
}
