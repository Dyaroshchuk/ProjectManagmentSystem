/**
 * @description JSON bodies of REST requests: to a DTO, to a map (to see which properties
 * were sent), and a map back to a DTO. A missing body, invalid JSON or a value of the wrong
 * type is a VALIDATION error (400).
 */
public with sharing class RestJson {
  /**
   * @description A JSON body as a DTO. Unknown properties are ignored.
   * @param body request body
   * @param type DTO type, e.g. MoveRequest.class
   * @return the DTO
   */
  public static Object toDto(String body, System.Type type) {
    requireBody(body);
    try {
      return JSON.deserialize(body, type);
    } catch (JSONException e) {
      throw invalid();
    }
  }

  /**
   * @description A JSON body that must be an object, as a map.
   * @param body request body
   * @return properties by name
   */
  public static Map<String, Object> toMap(String body) {
    requireBody(body);
    Object parsed;
    try {
      parsed = JSON.deserializeUntyped(body);
    } catch (JSONException e) {
      parsed = null;
    }
    if (!(parsed instanceof Map<String, Object>)) {
      throw invalid();
    }
    return (Map<String, Object>) parsed;
  }

  /**
   * @description Converts properties (e.g. a merged PATCH body) to a DTO.
   * @param values properties by name
   * @param type DTO type
   * @return the DTO
   */
  public static Object convert(Map<String, Object> values, System.Type type) {
    return toDto(JSON.serialize(values), type);
  }

  private static void requireBody(String body) {
    if (String.isBlank(body)) {
      throw new ValidationException(System.Label.PMIMP_Error_Api_Body_Required);
    }
  }

  private static ValidationException invalid() {
    return new ValidationException(System.Label.PMIMP_Error_Api_Invalid_Json);
  }
}
