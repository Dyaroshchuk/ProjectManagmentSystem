/**
 * REST framework: routing, path/query/body parsing, success statuses, the error contract
 * (code -> HTTP status, correlation ID) and rollback of failed writes. Uses a test handler.
 */
@IsTest
private class PmimpRestRouterTest {
  private static final String PROBE = 'rest-rollback-probe';

  private class EchoBody {
    public String name;
  }

  private class EchoHandler implements PmimpRestHandler {
    /**
     * @description Test routes.
     * @return routes
     */
    public List<RestRoute> routes() {
      return new List<RestRoute>{
        new RestRoute('GET', '/echo/{id}', 'get'),
        new RestRoute('POST', '/echo', 'create'),
        new RestRoute('DELETE', '/echo/{id}', 'remove'),
        new RestRoute('GET', '/records/{id}', 'record'),
        new RestRoute('GET', '/query', 'query'),
        new RestRoute('POST', '/fail/{code}', 'fail'),
        new RestRoute('POST', '/boom', 'boom')
      };
    }

    /**
     * @description Runs a test action.
     * @param action action
     * @param call request
     * @return response body
     */
    public Object handle(String action, RestCall call) {
      switch on action {
        when 'get' {
          return new Map<String, Object>{ 'id' => call.pathParam('id') };
        }
        when 'create' {
          EchoBody input = (EchoBody) call.bodyAs(EchoBody.class);
          call.status = 201;
          return input;
        }
        when 'record' {
          return new Map<String, Object>{ 'id' => call.pathId('id') };
        }
        when 'query' {
          return new Map<String, Object>{
            'n' => call.queryInteger('n'),
            'b' => call.queryBoolean('b'),
            's' => call.queryParam('s')
          };
        }
        when 'fail' {
          throw new PmimpException('failed').withCode(call.pathParam('code'));
        }
        when 'boom' {
          return boom();
        }
      }
      return null; // remove: 204
    }
  }

  // A write, then an unexpected error.
  private static Integer boom() {
    Database.insert(
      new Log__c(Type__c = 'Info', Source__c = PROBE),
      System.AccessLevel.SYSTEM_MODE
    );
    Integer zero = 0;
    return 1 / zero;
  }

  private static RestResponse send(String method, String uri, String body) {
    return send(method, request(uri, body, null));
  }

  private static RestResponse query(Map<String, String> params) {
    return send('GET', request('/v1/query', null, params));
  }

  private static RestRequest request(
    String uri,
    String body,
    Map<String, String> params
  ) {
    RestRequest request = new RestRequest();
    request.requestURI = uri;
    request.requestBody = body == null ? null : Blob.valueOf(body);
    if (params != null) {
      for (String name : params.keySet()) {
        request.addParameter(name, params.get(name));
      }
    }
    return request;
  }

  private static RestResponse send(String method, RestRequest request) {
    PmimpRestRouter.handlers = new List<PmimpRestHandler>{ new EchoHandler() };
    request.httpMethod = method;
    RestContext.request = request;
    RestContext.response = new RestResponse();
    switch on method {
      when 'GET' {
        PmimpRestRouter.doGet();
      }
      when 'POST' {
        PmimpRestRouter.doPost();
      }
      when 'PUT' {
        PmimpRestRouter.doPut();
      }
      when 'PATCH' {
        PmimpRestRouter.doPatch();
      }
      when else {
        PmimpRestRouter.doDelete();
      }
    }
    return RestContext.response;
  }

  private static RestResponse send(String method, String uri) {
    return send(method, uri, null);
  }

  private static Map<String, Object> json(RestResponse response) {
    return (Map<String, Object>) JSON.deserializeUntyped(
      response.responseBody.toString()
    );
  }

  @IsTest
  static void routesWithPathParametersAndSuccessStatuses() {
    RestResponse got = send('GET', '/v1/echo/PRJ%2012');
    Assert.areEqual(200, got.statusCode);
    Assert.areEqual('PRJ 12', json(got).get('id'), 'URL-decoded');
    Assert.areEqual('application/json', got.headers.get('Content-Type'));
    Assert.isNotNull(got.headers.get(RestResponseBuilder.CORRELATION_HEADER));

    RestResponse created = send('POST', '/v1/echo', '{"name":"A","extra":1}');
    Assert.areEqual(201, created.statusCode);
    Assert.areEqual(
      'A',
      json(created).get('name'),
      'unknown properties ignored'
    );

    RestResponse removed = send('DELETE', '/v1/echo/x');
    Assert.areEqual(204, removed.statusCode);
    Assert.isNull(removed.responseBody);
  }

  @IsTest
  static void unknownEndpointsAreNotFound() {
    for (
      RestResponse response : new List<RestResponse>{
        send('GET', '/v1/nothing'),
        send('PUT', '/v1/echo'),
        send('PATCH', '/v1/echo/x'),
        send('GET', '/v2/echo/x'),
        send('GET', '/v1/echo/x/y')
      }
    ) {
      Assert.areEqual(404, response.statusCode);
      Assert.areEqual(ErrorCodes.NOT_FOUND, json(response).get('code'));
    }
  }

  @IsTest
  static void errorCodesMapToHttpStatuses() {
    Map<String, Integer> expected = new Map<String, Integer>{
      ErrorCodes.VALIDATION => 400,
      ErrorCodes.OPEN_SUBTASKS => 400,
      ErrorCodes.LAST_OWNER => 400,
      ErrorCodes.FORBIDDEN => 403,
      ErrorCodes.NOT_FOUND => 404,
      ErrorCodes.CONFLICT => 409,
      ErrorCodes.STATUS_IN_USE => 409,
      ErrorCodes.CONFIRMATION_REQUIRED => 409
    };
    for (String code : expected.keySet()) {
      RestResponse response = send('POST', '/v1/fail/' + code);
      Map<String, Object> error = json(response);
      Assert.areEqual(expected.get(code), response.statusCode, code);
      Assert.areEqual(code, error.get('code'));
      Assert.areEqual('failed', error.get('message'));
      Assert.areEqual(
        response.headers.get(RestResponseBuilder.CORRELATION_HEADER),
        error.get('correlationId')
      );
    }
  }

  @IsTest
  static void unexpectedErrorsRollBackAndAreLoggedWithTheClientCorrelationId() {
    PmimpRestRouter.handlers = new List<PmimpRestHandler>{ new EchoHandler() };
    RestRequest request = new RestRequest();
    request.requestURI = '/v1/boom';
    request.addHeader('x-pmimp-correlation-id', 'client-42'); // any case
    RestContext.request = request;
    RestContext.response = new RestResponse();

    Test.startTest();
    PmimpRestRouter.doPost();
    Test.stopTest();

    RestResponse response = RestContext.response;
    Map<String, Object> error = json(response);
    Assert.areEqual(500, response.statusCode);
    Assert.areEqual(ErrorCodes.INTERNAL_ERROR, error.get('code'));
    Assert.areEqual(System.Label.PMIMP_Error_Unexpected, error.get('message'));
    Assert.areEqual('client-42', error.get('correlationId'));
    Assert.areEqual(
      'client-42',
      response.headers.get(RestResponseBuilder.CORRELATION_HEADER)
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Log__c WHERE Source__c = :PROBE WITH SYSTEM_MODE],
      'the write was rolled back'
    );
    Log__c logged = [
      SELECT Type__c, Error_Code__c, Source__c
      FROM Log__c
      WHERE Correlation_Id__c = 'client-42'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Error', logged.Type__c);
    Assert.areEqual(ErrorCodes.INTERNAL_ERROR, logged.Error_Code__c);
    Assert.areEqual('PmimpRestRouter', logged.Source__c);
  }

  @IsTest
  static void unsafeClientCorrelationIdsAreIgnored() {
    PmimpRestRouter.handlers = new List<PmimpRestHandler>{ new EchoHandler() };
    RestRequest request = new RestRequest();
    request.requestURI = '/v1/echo/x';
    request.addHeader(
      RestResponseBuilder.CORRELATION_HEADER,
      'bad id <script>'
    );
    RestContext.request = request;
    RestContext.response = new RestResponse();
    PmimpRestRouter.doGet();
    Assert.areNotEqual(
      'bad id <script>',
      RestContext.response.headers.get(RestResponseBuilder.CORRELATION_HEADER)
    );
  }

  @IsTest
  static void queryParametersAreTyped() {
    Map<String, Object> values = json(
      query(new Map<String, String>{ 'n' => '25', 'b' => 'TRUE', 's' => 'x' })
    );
    Assert.areEqual(25, values.get('n'));
    Assert.areEqual(true, values.get('b'));
    Assert.areEqual('x', values.get('s'));
    Assert.isNull(
      json(send('GET', '/v1/query')).get('n'),
      'absent parameters are null'
    );
  }

  @IsTest
  static void badInputIsAValidationError() {
    List<RestResponse> bad = new List<RestResponse>{
      query(new Map<String, String>{ 'n' => 'abc' }),
      query(new Map<String, String>{ 'n' => '-1' }),
      query(new Map<String, String>{ 'b' => 'maybe' }),
      send('POST', '/v1/echo', ''),
      send('POST', '/v1/echo', '{"name":')
    };
    for (RestResponse response : bad) {
      Assert.areEqual(400, response.statusCode);
      Assert.areEqual(ErrorCodes.VALIDATION, json(response).get('code'));
    }
    Assert.areEqual(
      new List<Object>{ 'n' },
      json(bad[0]).get('fields'),
      'names the parameter'
    );

    RestResponse notAnId = send('GET', '/v1/records/not-an-id');
    Assert.areEqual(
      404,
      notAnId.statusCode,
      'a malformed ID is like a hidden record'
    );
    Assert.areEqual(ErrorCodes.NOT_FOUND, json(notAnId).get('code'));
    Assert.isTrue(RestRoute.segmentsOf(null).isEmpty(), 'no path, no segments');
  }
}
