/**
 * @description Save a workflow from LWC or REST (PUT /v1/projects/{id}/workflow): a new
 * definition as JSON, or a template to switch to, plus the version the client loaded and
 * where items of removed statuses go.
 */
public with sharing class WorkflowSaveRequest {
  /** @description Project. */
  @AuraEnabled
  public Id projectId { get; set; }
  /** @description WorkflowDto.version the client loaded. */
  @AuraEnabled
  public Integer version { get; set; }
  /** @description New definition as workflow JSON; blank when switching template. */
  @AuraEnabled
  public String definitionJson { get; set; }
  /** @description Template to switch to; blank when sending a definition. */
  @AuraEnabled
  public String templateKey { get; set; }
  /** @description New status per removed status that items still use. */
  @AuraEnabled
  public Map<String, String> statusMapping { get; set; }

  /**
   * @description The service request.
   * @return WorkflowService.SaveRequest
   * @throws ValidationException when definitionJson is not workflow JSON
   */
  public WorkflowService.SaveRequest toServiceRequest() {
    WorkflowService.SaveRequest request = new WorkflowService.SaveRequest();
    request.projectId = projectId;
    request.version = version;
    request.templateKey = String.isBlank(templateKey) ? null : templateKey;
    request.statusMapping = statusMapping;
    if (String.isNotBlank(definitionJson)) {
      request.definition = WorkflowDefinition.parse(definitionJson);
    }
    return request;
  }
}
