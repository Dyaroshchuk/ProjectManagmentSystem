/**
 * @description /v1/projects/{id}/workflow: read the workflow, replace its definition or
 * switch template. PUT takes {version, definition (object) | templateKey, statusMapping}.
 */
public with sharing class WorkflowRestHandler implements PmimpRestHandler {
  private static final String PATH = '/projects/{id}/workflow';

  /**
   * @description Routes of this resource.
   * @return routes
   */
  public List<RestRoute> routes() {
    return new List<RestRoute>{
      new RestRoute('GET', PATH, 'get'),
      new RestRoute('PUT', PATH, 'save')
    };
  }

  /**
   * @description Runs one action.
   * @param action action of the matched route
   * @param call the request
   * @return the workflow
   */
  public Object handle(String action, RestCall call) {
    Id projectId = call.pathId('id');
    if (action == 'get') {
      return WorkflowService.instance.getWorkflowForEditing(projectId);
    }
    Map<String, Object> body = call.bodyMap();
    if (body.get('definition') != null) {
      body.put('definitionJson', JSON.serialize(body.remove('definition')));
    }
    WorkflowSaveRequest request = (WorkflowSaveRequest) RestJson.convert(
      body,
      WorkflowSaveRequest.class
    );
    request.projectId = projectId;
    return WorkflowService.instance.saveWorkflow(request.toServiceRequest());
  }
}
