/**
 * @description A project's board in one call (GET /v1/projects/{id}/board): every column of
 * the workflow, in order, with its first items.
 */
public with sharing class BoardDto {
  /** @description Project. */
  @AuraEnabled
  public Id projectId;
  /** @description Project name. */
  @AuraEnabled
  public String projectName;
  /** @description True when the project or its workspace is archived (no changes allowed). */
  @AuraEnabled
  public Boolean readOnly;
  /** @description Workflow version the board was built from. */
  @AuraEnabled
  public Integer workflowVersion;
  /** @description Columns in workflow order. */
  @AuraEnabled
  public List<BoardColumnDto> columns = new List<BoardColumnDto>();
}
