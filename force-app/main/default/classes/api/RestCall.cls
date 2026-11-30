/**
 * @description One REST request as handlers see it: method, path below /v1, path and query
 * parameters, JSON body. Bad input becomes a VALIDATION error (400) naming the parameter;
 * a malformed record ID in the path is NOT_FOUND (404), like a record the caller can't see.
 */
public with sharing class RestCall {
  /** @description HTTP method. */
  public final String method;
  /** @description Path segments below /v1, URL-decoded. */
  public final List<String> path;
  /** @description Path parameters of the matched route. */
  public Map<String, String> pathParams = new Map<String, String>();
  /** @description Status of a successful response; null = 200 (204 without a body). */
  public Integer status;

  private final Map<String, String> query;
  private final String body;

  /**
   * @description A request.
   * @param method HTTP method
   * @param request the Apex REST request
   */
  public RestCall(String method, RestRequest request) {
    this.method = method;
    List<String> segments = RestRoute.segmentsOf(request.requestURI);
    this.path = (!segments.isEmpty() && segments[0] == PmimpRestRouter.VERSION)
      ? sublist(segments, 1)
      : null;
    this.query = request.params;
    this.body = request.requestBody == null
      ? null
      : request.requestBody.toString();
  }

  /**
   * @description A path parameter as text (e.g. a work item ID or key).
   * @param name parameter name in the route template
   * @return value
   */
  public String pathParam(String name) {
    return pathParams.get(name);
  }

  /**
   * @description A path parameter that must be a record ID.
   * @param name parameter name in the route template
   * @return the ID
   */
  public Id pathId(String name) {
    try {
      return Id.valueOf(pathParams.get(name));
    } catch (Exception e) {
      throw new NotFoundException(
        System.Label.PMIMP_Error_Api_Record_Not_Found
      );
    }
  }

  /**
   * @description A query parameter.
   * @param name parameter name
   * @return value, or null when absent or blank
   */
  public String queryParam(String name) {
    String value = query.get(name);
    return String.isBlank(value) ? null : value;
  }

  /**
   * @description A whole-number query parameter.
   * @param name parameter name
   * @return value, or null when absent
   */
  public Integer queryInteger(String name) {
    String value = queryParam(name);
    if (value == null) {
      return null;
    }
    if (!value.isNumeric() || value.length() > 9) {
      throw invalidParameter(name);
    }
    return Integer.valueOf(value);
  }

  /**
   * @description A yes/no query parameter (true/false).
   * @param name parameter name
   * @return value, or null when absent
   */
  public Boolean queryBoolean(String name) {
    String value = queryParam(name);
    if (value == null) {
      return null;
    }
    if (!value.equalsIgnoreCase('true') && !value.equalsIgnoreCase('false')) {
      throw invalidParameter(name);
    }
    return Boolean.valueOf(value);
  }

  /**
   * @description A query parameter that must be a record ID.
   * @param name parameter name
   * @return the ID, or null when absent
   */
  public Id queryId(String name) {
    String value = queryParam(name);
    if (value == null) {
      return null;
    }
    if (!(value instanceof Id)) {
      throw invalidParameter(name);
    }
    return Id.valueOf(value);
  }

  /**
   * @description The JSON body as a map (a JSON object), e.g. to see which properties a
   * PATCH sends.
   * @return properties by name
   */
  public Map<String, Object> bodyMap() {
    return RestJson.toMap(body);
  }

  /**
   * @description The JSON body as a map, or an empty map when there is no body.
   * @return properties by name
   */
  public Map<String, Object> bodyMapOrEmpty() {
    return String.isBlank(body) ? new Map<String, Object>() : bodyMap();
  }

  /**
   * @description The JSON body as a DTO. Unknown properties are ignored.
   * @param type DTO type, e.g. MoveRequest.class
   * @return the DTO
   */
  public Object bodyAs(System.Type type) {
    return RestJson.toDto(body, type);
  }

  private static List<String> sublist(List<String> values, Integer start) {
    List<String> result = new List<String>();
    for (Integer i = start; i < values.size(); i++) {
      result.add(values[i]);
    }
    return result;
  }

  private static PmimpException invalidParameter(String name) {
    return new ValidationException(
        String.format(
          System.Label.PMIMP_Error_Api_Invalid_Parameter,
          new List<Object>{ name }
        )
      )
      .withField(name);
  }
}
