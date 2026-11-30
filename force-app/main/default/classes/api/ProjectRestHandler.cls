/**
 * @description /v1/projects: create a project from a template, and its board.
 */
public with sharing class ProjectRestHandler implements PmimpRestHandler {
  /**
   * @description Routes of this resource.
   * @return routes
   */
  public List<RestRoute> routes() {
    return new List<RestRoute>{
      new RestRoute('POST', '/projects', 'create'),
      new RestRoute('GET', '/projects/{id}/board', 'board')
    };
  }

  /**
   * @description Runs one action.
   * @param action action of the matched route
   * @param call the request
   * @return response DTO
   */
  public Object handle(String action, RestCall call) {
    if (action == 'board') {
      return BoardService.instance.getBoard(
        call.pathId('id'),
        filtersOf(call),
        call.queryInteger('limitPerColumn')
      );
    }
    ProjectService.NewProject body = (ProjectService.NewProject) call.bodyAs(
      ProjectService.NewProject.class
    );
    Project__c project = ProjectService.instance.createProjects(
      new List<ProjectService.NewProject>{ body }
    )[0];
    call.status = 201;
    return WorkspaceReadService.instance.getProjectsById(
      new Set<Id>{ project.Id }
    )[0];
  }

  /**
   * @description Board filters from the query: assigneeId, mineOnly.
   * @param call the request
   * @return filters
   */
  public static BoardFilters filtersOf(RestCall call) {
    BoardFilters filters = new BoardFilters();
    filters.assigneeId = call.queryId('assigneeId');
    filters.mineOnly = call.queryBoolean('mineOnly');
    return filters;
  }
}
