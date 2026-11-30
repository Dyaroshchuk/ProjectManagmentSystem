/**
 * @description One board column: a workflow status with its first items.
 */
public with sharing class BoardColumnDto {
  /** @description Status key. */
  @AuraEnabled
  public String statusKey;
  /** @description Column title. */
  @AuraEnabled
  public String label;
  /** @description NOT_STARTED, IN_PROGRESS or DONE. */
  @AuraEnabled
  public String category;
  /** @description Column color, e.g. #2F80ED. */
  @AuraEnabled
  public String color;
  /** @description Items matching the filters (DONE columns: completed in the last 14 days). */
  @AuraEnabled
  public Integer totalCount;
  /** @description Whether more items follow; fetch them with nextCursor. */
  @AuraEnabled
  public Boolean hasMore;
  /** @description Opaque cursor for the next page, or null. */
  @AuraEnabled
  public String nextCursor;
  /** @description Items in board order. */
  @AuraEnabled
  public List<WorkItemDto> items = new List<WorkItemDto>();
}
