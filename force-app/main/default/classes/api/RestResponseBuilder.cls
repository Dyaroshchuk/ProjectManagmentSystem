/**
 * @description Writes Apex REST responses: JSON body (nulls left out), HTTP status and the
 * X-PMIMP-Correlation-Id header. Errors use the one error payload ({@link ErrorDto}) and map
 * codes to HTTP statuses (HLD/LLD section 8):
 * 403 FORBIDDEN, 404 NOT_FOUND, 409 CONFLICT / STATUS_IN_USE / CONFIRMATION_REQUIRED,
 * 500 INTERNAL_ERROR (logged to Log__c), 400 every other code.
 */
public with sharing class RestResponseBuilder {
  /** @description Response header with the request's correlation ID. */
  public static final String CORRELATION_HEADER = 'X-PMIMP-Correlation-Id';

  private static final Map<String, Integer> STATUS_BY_CODE = new Map<String, Integer>{
    ErrorCodes.FORBIDDEN => 403,
    ErrorCodes.NOT_FOUND => 404,
    ErrorCodes.CONFLICT => 409,
    ErrorCodes.STATUS_IN_USE => 409,
    ErrorCodes.CONFIRMATION_REQUIRED => 409,
    ErrorCodes.INTERNAL_ERROR => 500
  };

  private final RestResponse response;

  /**
   * @description Builder for one response.
   * @param response the Apex REST response
   */
  public RestResponseBuilder(RestResponse response) {
    this.response = response;
  }

  /**
   * @description A successful response.
   * @param status HTTP status, null = 200 (204 when there is no body)
   * @param body DTO to serialize, or null
   */
  public void success(Integer status, Object body) {
    if (body == null) {
      write(status == null ? 204 : status, null);
    } else {
      write(status == null ? 200 : status, body);
    }
  }

  /**
   * @description An error response; unexpected errors are logged first.
   * @param e the exception
   */
  public void error(Exception e) {
    ErrorDto dto = ErrorDto.fromException(e);
    Integer status = statusFor(dto.code);
    if (status == 500) {
      Logger.error('PmimpRestRouter', e).withCode(dto.code);
      Logger.flush();
    }
    write(status, dto);
  }

  /**
   * @description HTTP status of an error code.
   * @param code code from {@link ErrorCodes}
   * @return HTTP status
   */
  public static Integer statusFor(String code) {
    Integer status = STATUS_BY_CODE.get(code);
    return status == null ? 400 : status;
  }

  private void write(Integer status, Object body) {
    response.statusCode = status;
    response.addHeader(CORRELATION_HEADER, Logger.getCorrelationId());
    if (body != null) {
      response.addHeader('Content-Type', 'application/json');
      response.responseBody = Blob.valueOf(JSON.serialize(body, true));
    }
  }
}
