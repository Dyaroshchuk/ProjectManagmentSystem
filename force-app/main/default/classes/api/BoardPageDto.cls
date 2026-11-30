/**
 * @description The next items of one column ("load more", GET /v1/work-items?cursor=).
 */
public with sharing class BoardPageDto {
  /** @description Items in board order. */
  @AuraEnabled
  public List<WorkItemDto> items = new List<WorkItemDto>();
  /** @description Whether more items follow. */
  @AuraEnabled
  public Boolean hasMore;
  /** @description Cursor for the next page, or null. */
  @AuraEnabled
  public String nextCursor;
}
