/**
 * @description A project's workflow as the API and LWC see it (GET/PUT
 * /v1/projects/{id}/workflow). Clients send {@code version} back when saving.
 */
public with sharing class WorkflowDto {
  /** @description Project the workflow belongs to. */
  public Id projectId;
  /** @description Workflow record. */
  public Id workflowId;
  /** @description Optimistic lock: send it back unchanged when saving. */
  public Integer version;
  /** @description Template the workflow was created from or last switched to. */
  public String templateKey;
  /** @description Statuses and transitions. */
  public WorkflowDefinition definition;
  /** @description True while items are being moved to new statuses in the background. */
  public Boolean remapInProgress = false;

  /**
   * @description DTO of a workflow record.
   * @param workflow record with Project__c, Definition__c, Version__c, Template_Key__c
   * @return the DTO
   */
  public static WorkflowDto fromRecord(Workflow__c workflow) {
    WorkflowDto dto = new WorkflowDto();
    dto.projectId = workflow.Project__c;
    dto.workflowId = workflow.Id;
    dto.version = workflow.Version__c?.intValue();
    dto.templateKey = workflow.Template_Key__c;
    dto.definition = WorkflowDefinition.parse(workflow.Definition__c);
    return dto;
  }
}
