/**
 * @description A page of a work item's history (GET /v1/work-items/{id}/activity).
 */
public with sharing class ActivityPageDto {
  /** @description Entries, newest first. */
  @AuraEnabled
  public List<ActivityDto> entries = new List<ActivityDto>();
  /** @description Whether older entries follow. */
  @AuraEnabled
  public Boolean hasMore = false;
  /** @description Offset of the next page. */
  @AuraEnabled
  public Integer nextOffset;
}
