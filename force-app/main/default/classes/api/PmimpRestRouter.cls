/**
 * @description The one Apex REST entry point: /services/apexrest/v1/*. Finds the route
 * (method + path) among the resource handlers, runs it and writes the response with
 * {@link RestResponseBuilder}. Calls run as the user (with sharing). A write that fails is
 * rolled back as a whole before the error response is written. A client may send its own
 * X-PMIMP-Correlation-Id (letters, digits, - and _; up to 64), echoed back and stored in Log__c.
 */
@SuppressWarnings('PMD.AvoidGlobalModifier')
@RestResource(urlMapping='/v1/*')
global with sharing class PmimpRestRouter {
  /** @description API version segment. */
  public static final String VERSION = 'v1';

  private static final Pattern CLIENT_CORRELATION = Pattern.compile(
    '^[A-Za-z0-9_-]{1,64}$'
  );

  // Resource handlers, tried in this order.
  @TestVisible
  private static List<PmimpRestHandler> handlers = new List<PmimpRestHandler>{
    new WorkspaceRestHandler(),
    new ProjectRestHandler(),
    new WorkflowRestHandler(),
    new WorkItemRestHandler()
  };

  /** @description GET. */
  @HttpGet
  global static void doGet() {
    dispatch('GET');
  }

  /** @description POST. */
  @HttpPost
  global static void doPost() {
    dispatch('POST');
  }

  /** @description PUT. */
  @HttpPut
  global static void doPut() {
    dispatch('PUT');
  }

  /** @description PATCH. */
  @HttpPatch
  global static void doPatch() {
    dispatch('PATCH');
  }

  /** @description DELETE. */
  @HttpDelete
  global static void doDelete() {
    dispatch('DELETE');
  }

  private static void dispatch(String method) {
    RestRequest request = RestContext.request;
    useClientCorrelationId(request.headers);
    RestResponseBuilder response = new RestResponseBuilder(
      RestContext.response
    );
    Savepoint savepoint = method == 'GET' ? null : Database.setSavepoint();
    try {
      RestCall call = new RestCall(method, request);
      Object body = run(call);
      response.success(call.status, body);
    } catch (Exception e) {
      if (savepoint != null) {
        Database.rollback(savepoint);
      }
      response.error(e);
    }
  }

  private static Object run(RestCall call) {
    if (call.path != null) {
      for (PmimpRestHandler handler : handlers) {
        for (RestRoute route : handler.routes()) {
          Map<String, String> params = route.method == call.method
            ? route.match(call.path)
            : null;
          if (params != null) {
            call.pathParams = params;
            return handler.handle(route.action, call);
          }
        }
      }
    }
    throw new NotFoundException(System.Label.PMIMP_Error_Api_No_Endpoint);
  }

  // Header names arrive in any case (HTTP/2 lowercases them); the map is case-sensitive.
  private static void useClientCorrelationId(Map<String, String> headers) {
    for (String name : headers == null ? new Set<String>() : headers.keySet()) {
      String value = headers.get(name);
      if (
        name.equalsIgnoreCase(RestResponseBuilder.CORRELATION_HEADER) &&
        value != null &&
        CLIENT_CORRELATION.matcher(value).matches()
      ) {
        Logger.setCorrelationId(value);
      }
    }
  }
}
