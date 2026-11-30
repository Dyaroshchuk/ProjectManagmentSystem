/**
 * @description One work item with what the item modal shows beyond the card: description,
 * active subtasks and whether the caller may edit it.
 */
public with sharing class WorkItemDetailDto {
  /** @description The item. */
  @AuraEnabled
  public WorkItemDto item;
  /** @description Description. */
  @AuraEnabled
  public String description;
  /** @description Active subtasks in board order. */
  @AuraEnabled
  public List<WorkItemDto> subtasks = new List<WorkItemDto>();
  /** @description Whether the caller may change it (Owner, Admin, Member; not archived). */
  @AuraEnabled
  public Boolean canEdit;
}
