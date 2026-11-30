/**
 * @description A REST resource handler (workspaces, projects, work items...). The router
 * asks it for its routes and calls {@link #handle(String, RestCall)} with the action of the
 * matched route. Handlers are thin: parse the call, call a service, return a DTO.
 */
public interface PmimpRestHandler {
  /**
   * @description Routes this handler serves, e.g. GET /workspaces/{id}/members.
   * @return routes
   */
  List<RestRoute> routes();

  /**
   * @description Runs one action.
   * @param action action name of the matched route
   * @param call the request (path parameters, query, body); set call.status for non-200
   * @return the response DTO, or null for 204 No Content
   */
  Object handle(String action, RestCall call);
}
