/**
 * @description A work item as the board, LWC and REST API see it. Datetimes are UTC and
 * serialize as ISO 8601. Never an SObject (rule 4).
 */
// One field per card attribute: the shape is the API contract, not a design smell.
@SuppressWarnings('PMD.TooManyFields')
public with sharing class WorkItemDto {
  /** @description Record ID. */
  @AuraEnabled
  public Id id;
  /** @description Key, e.g. PRJ-123. */
  @AuraEnabled
  public String key;
  /** @description Title. */
  @AuraEnabled
  public String title;
  /** @description Project. */
  @AuraEnabled
  public Id projectId;
  /** @description Workflow status key. */
  @AuraEnabled
  public String statusKey;
  /** @description NOT_STARTED, IN_PROGRESS or DONE. */
  @AuraEnabled
  public String statusCategory;
  /** @description Order inside the column, lowest first. */
  @AuraEnabled
  public Decimal position;
  /** @description Priority picklist value. */
  @AuraEnabled
  public String priority;
  /** @description Assignee, or null. */
  @AuraEnabled
  public Id assigneeId;
  /** @description Assignee's name, or null. */
  @AuraEnabled
  public String assigneeName;
  /** @description Due date and time (UTC), or null. */
  @AuraEnabled
  public Datetime dueAt;
  /** @description When it entered a DONE status (UTC), or null. */
  @AuraEnabled
  public Datetime completedAt;
  /** @description Whether it is a subtask. */
  @AuraEnabled
  public Boolean isSubtask;
  /** @description Parent item, or null. */
  @AuraEnabled
  public Id parentId;
  /** @description Parent's key, or null. */
  @AuraEnabled
  public String parentKey;
  /** @description Parent's title, or null. */
  @AuraEnabled
  public String parentTitle;
  /** @description Last change (UTC); clients send it back to detect conflicts. */
  @AuraEnabled
  public Datetime lastModifiedAt;

  /**
   * @description DTO of a work item.
   * @param item record with the fields of WorkItemSelector
   * @return the DTO
   */
  public static WorkItemDto fromRecord(Work_Item__c item) {
    WorkItemDto dto = new WorkItemDto();
    dto.id = item.Id;
    dto.key = item.Name;
    dto.title = item.Title__c;
    dto.projectId = item.Project__c;
    dto.statusKey = item.Status_Key__c;
    dto.statusCategory = item.Status_Category__c;
    dto.position = item.Position__c;
    dto.priority = item.Priority__c;
    dto.assigneeId = item.Assignee__c;
    dto.assigneeName = item.Assignee__r?.Name;
    dto.dueAt = item.Due_At__c;
    dto.completedAt = item.Completed_At__c;
    dto.isSubtask = item.Parent__c != null;
    dto.parentId = item.Parent__c;
    dto.parentKey = item.Parent__r?.Name;
    dto.parentTitle = item.Parent__r?.Title__c;
    dto.lastModifiedAt = item.LastModifiedDate;
    return dto;
  }
}
