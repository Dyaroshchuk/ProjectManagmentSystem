/**
 * @description One REST route: HTTP method + path template below /v1 + action name, e.g.
 * {@code new RestRoute('POST', '/work-items/{id}/move', 'move')}. Template segments in
 * braces are path parameters.
 */
public with sharing class RestRoute {
  /** @description HTTP method (GET, POST, PUT, PATCH, DELETE). */
  public final String method;
  /** @description Action name passed to the handler. */
  public final String action;
  private final List<String> segments;

  /**
   * @description A route.
   * @param method HTTP method
   * @param template path below /v1, e.g. /workspaces/{id}/members
   * @param action action name
   */
  public RestRoute(String method, String template, String action) {
    this.method = method.toUpperCase();
    this.segments = segmentsOf(template);
    this.action = action;
  }

  /**
   * @description Matches request path segments (below /v1) against the template.
   * @param path request path segments
   * @return path parameters by name, or null when the path doesn't match
   */
  public Map<String, String> match(List<String> path) {
    if (path.size() != segments.size()) {
      return null;
    }
    Map<String, String> params = new Map<String, String>();
    for (Integer i = 0; i < segments.size(); i++) {
      String segment = segments[i];
      if (segment.startsWith('{') && segment.endsWith('}')) {
        params.put(segment.substring(1, segment.length() - 1), path[i]);
      } else if (!segment.equals(path[i])) {
        return null;
      }
    }
    return params;
  }

  /**
   * @description Splits a path into URL-decoded segments; the query string is dropped.
   * @param value path such as /v1/work-items/PRJ-1
   * @return segments without empty ones
   */
  public static List<String> segmentsOf(String value) {
    List<String> segments = new List<String>();
    if (value == null) {
      return segments;
    }
    for (String part : value.substringBefore('?').split('/')) {
      if (String.isNotBlank(part)) {
        segments.add(EncodingUtil.urlDecode(part, 'UTF-8'));
      }
    }
    return segments;
  }
}
