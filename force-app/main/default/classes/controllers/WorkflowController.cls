/**
 * @description LWC entry points of the workflow editor. Thin (rule 4): delegates to
 * {@link WorkflowService} and turns errors into the {@link ErrorDto} payload (VALIDATION
 * with details.errors, CONFLICT with details.currentVersion, STATUS_IN_USE with
 * details.statuses).
 */
public with sharing class WorkflowController {
  /**
   * @description A project's workflow, with canEdit for Owners and Admins.
   * @param projectId project
   * @return the workflow
   */
  @AuraEnabled
  public static WorkflowDto getWorkflow(Id projectId) {
    try {
      return WorkflowService.instance.getWorkflowForEditing(projectId);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Saves a definition or switches template.
   * @param request project, version, definition JSON or template, status mapping
   * @return the saved workflow
   */
  @AuraEnabled
  public static WorkflowDto saveWorkflow(WorkflowSaveRequest request) {
    try {
      if (request == null) {
        request = new WorkflowSaveRequest();
      }
      return WorkflowService.instance.saveWorkflow(request.toServiceRequest());
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Workflow templates, in display order.
   * @return templates
   */
  @AuraEnabled(cacheable=true)
  public static List<WorkflowTemplateDto> getTemplates() {
    try {
      List<WorkflowTemplateDto> templates = new List<WorkflowTemplateDto>();
      for (
        Workflow_Template__mdt template : WorkflowTemplateSelector.instance.selectAll()
      ) {
        templates.add(WorkflowTemplateDto.fromRecord(template));
      }
      return templates;
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }
}
