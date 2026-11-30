/**
 * @description Create or edit a work item (POST /v1/work-items, PATCH /v1/work-items/{id},
 * the item modal). On create, projectId or parentId says where the item goes (a subtask
 * takes its parent's project). On edit, id and lastModifiedAt are required.
 */
// Aura input classes need { get; set; } properties, so the Boolean setter is unavoidable.
@SuppressWarnings('PMD.AvoidBooleanMethodParameters, PMD.TooManyFields')
public with sharing class ItemInput {
  /** @description Item to edit; null to create. */
  @AuraEnabled
  public Id id { get; set; }
  /** @description Project of a new item (or take the parent's). */
  @AuraEnabled
  public Id projectId { get; set; }
  /** @description Parent of a new subtask. */
  @AuraEnabled
  public Id parentId { get; set; }
  /** @description Title (required). */
  @AuraEnabled
  public String title { get; set; }
  /** @description Description. */
  @AuraEnabled
  public String description { get; set; }
  /** @description Status key; blank on create = the workflow's default status. */
  @AuraEnabled
  public String statusKey { get; set; }
  /** @description Priority picklist value. */
  @AuraEnabled
  public String priority { get; set; }
  /** @description Assignee (an active member), or null. */
  @AuraEnabled
  public Id assigneeId { get; set; }
  /** @description Due date and time (UTC), or null. */
  @AuraEnabled
  public Datetime dueAt { get; set; }
  /** @description WorkItemDto.lastModifiedAt the client saw (edit). */
  @AuraEnabled
  public Datetime lastModifiedAt { get; set; }
  /** @description Confirms that a DONE parent may reopen. */
  @AuraEnabled
  public Boolean confirmParentReopen { get; set; }
}
