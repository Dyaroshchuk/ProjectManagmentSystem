/**
 * The v1 REST endpoints end to end (router -> handlers -> services), as the users of team
 * API: ApiOwner (may create workspaces), ApiMember, ApiViewer and ApiOutsider.
 */
@IsTest
private class RestApiTest {
  private static String actingAs = 'ApiOwner';

  @TestSetup
  static void setup() {
    PmimpTestData.createTeamProject('Api', 'API');
  }

  private static User user(String lastName) {
    return [
      SELECT Id
      FROM User
      WHERE LastName = :lastName
      WITH SYSTEM_MODE
    ];
  }

  private static Project__c project() {
    return [
      SELECT Id, Workspace__c
      FROM Project__c
      WHERE Key_Prefix__c = 'API'
      WITH SYSTEM_MODE
    ];
  }

  // Sends a request as {@code actingAs}; the query string becomes parameters.
  private static RestResponse send(String method, String uri, Object body) {
    RestRequest request = new RestRequest();
    request.httpMethod = method;
    request.requestURI = uri.substringBefore('?');
    for (String pair : uri.substringAfter('?').split('&')) {
      if (pair.contains('=')) {
        request.addParameter(
          pair.substringBefore('='),
          pair.substringAfter('=')
        );
      }
    }
    if (body != null) {
      request.requestBody = Blob.valueOf(
        body instanceof String ? (String) body : JSON.serialize(body)
      );
    }
    RestContext.request = request;
    RestContext.response = new RestResponse();
    System.runAs(user(actingAs)) {
      dispatch(method);
    }
    return RestContext.response;
  }

  private static void dispatch(String method) {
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
  }

  private static Object parsed(RestResponse response) {
    return JSON.deserializeUntyped(response.responseBody.toString());
  }

  private static Map<String, Object> object(RestResponse response) {
    return (Map<String, Object>) parsed(response);
  }

  private static List<Object> array(RestResponse response) {
    return (List<Object>) parsed(response);
  }

  private static void assertError(
    Integer status,
    String code,
    RestResponse response
  ) {
    Assert.areEqual(
      status,
      response.statusCode,
      'body: ' + response.responseBody?.toString()
    );
    Assert.areEqual(code, object(response).get('code'));
  }

  // ---- Workspaces --------------------------------------------------------------

  @IsTest
  static void workspacesListAndCreate() {
    actingAs = 'ApiMember';
    List<Object> mine = array(send('GET', '/v1/workspaces', null));
    Assert.areEqual(1, mine.size());
    Map<String, Object> workspace = (Map<String, Object>) mine[0];
    Assert.areEqual('API', workspace.get('name'));
    Assert.areEqual('Member', workspace.get('role'));
    assertError(
      403,
      ErrorCodes.FORBIDDEN,
      send('POST', '/v1/workspaces', new Map<String, Object>{ 'name' => 'X' })
    );

    actingAs = 'ApiOutsider';
    Assert.isTrue(array(send('GET', '/v1/workspaces', null)).isEmpty());

    actingAs = 'ApiOwner';
    RestResponse created = send(
      'POST',
      '/v1/workspaces',
      new Map<String, Object>{ 'name' => 'Second', 'description' => 'D' }
    );
    Assert.areEqual(201, created.statusCode, created.responseBody.toString());
    Assert.areEqual('Second', object(created).get('name'));
    Assert.areEqual('Owner', object(created).get('role'));
    assertError(
      400,
      ErrorCodes.VALIDATION,
      send('POST', '/v1/workspaces', new Map<String, Object>{ 'name' => ' ' })
    );
  }

  @IsTest
  static void membersAreListedAddedChangedAndRemoved() {
    Id workspaceId = project().Workspace__c;
    String members = '/v1/workspaces/' + workspaceId + '/members';

    actingAs = 'ApiViewer';
    Assert.areEqual(3, array(send('GET', members, null)).size());
    assertError(
      403,
      ErrorCodes.FORBIDDEN,
      send(
        'POST',
        members,
        new Map<String, Object>{
          'userId' => user('ApiOutsider').Id,
          'role' => 'Member'
        }
      )
    );
    actingAs = 'ApiOutsider';
    assertError(404, ErrorCodes.NOT_FOUND, send('GET', members, null));

    actingAs = 'ApiOwner';
    RestResponse added = send(
      'POST',
      members,
      new Map<String, Object>{
        'userId' => user('ApiOutsider').Id,
        'role' => 'Member'
      }
    );
    Assert.areEqual(201, added.statusCode, added.responseBody.toString());
    String memberId = (String) object(added).get('memberId');
    Assert.areEqual('Member', object(added).get('role'));

    RestResponse changed = send(
      'PATCH',
      members + '/' + memberId,
      new Map<String, Object>{ 'role' => 'Viewer' }
    );
    Assert.areEqual(200, changed.statusCode, changed.responseBody.toString());
    Assert.areEqual('Viewer', object(changed).get('role'));

    Assert.areEqual(
      204,
      send('DELETE', members + '/' + memberId, null).statusCode
    );
    Assert.areEqual(3, array(send('GET', members, null)).size());
    assertError(
      404,
      ErrorCodes.NOT_FOUND,
      send('DELETE', members + '/' + project().Id, null)
    );
  }

  @IsTest
  static void ownershipIsTransferred() {
    Id workspaceId = project().Workspace__c;
    RestResponse response = send(
      'POST',
      '/v1/workspaces/' + workspaceId + '/transfer-ownership',
      new Map<String, Object>{ 'userId' => user('ApiMember').Id }
    );
    Assert.areEqual(
      204,
      response.statusCode,
      'body: ' + response.responseBody?.toString()
    );
    Assert.areEqual(
      user('ApiMember').Id,
      [
        SELECT OwnerId
        FROM Workspace__c
        WHERE Id = :workspaceId
        WITH SYSTEM_MODE
      ]
      .OwnerId
    );
  }

  // ---- Projects, board, workflow -----------------------------------------------

  @IsTest
  static void projectsAreListedAndCreated() {
    Id workspaceId = project().Workspace__c;
    String projects = '/v1/workspaces/' + workspaceId + '/projects';
    actingAs = 'ApiViewer';
    List<Object> listed = array(send('GET', projects, null));
    Assert.areEqual(1, listed.size());
    Assert.areEqual('API', ((Map<String, Object>) listed[0]).get('keyPrefix'));

    actingAs = 'ApiOwner';
    RestResponse created = send(
      'POST',
      '/v1/projects',
      new Map<String, Object>{
        'workspaceId' => workspaceId,
        'name' => 'Docs',
        'keyPrefix' => 'doc',
        'templateKey' => 'Content'
      }
    );
    Assert.areEqual(201, created.statusCode, created.responseBody.toString());
    Assert.areEqual('DOC', object(created).get('keyPrefix'));
    Assert.areEqual(2, array(send('GET', projects, null)).size());
    Database.update(
      new Project__c(
        Id = (Id) object(created).get('id'),
        Is_Archived__c = true
      ),
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.areEqual(
      1,
      array(send('GET', projects, null)).size(),
      'active only'
    );
    Assert.areEqual(
      2,
      array(send('GET', projects + '?includeArchived=true', null)).size()
    );
  }

  @IsTest
  static void boardAndWorkflow() {
    Id projectId = project().Id;
    actingAs = 'ApiViewer';
    RestResponse board = send(
      'GET',
      '/v1/projects/' + projectId + '/board?limitPerColumn=10&mineOnly=false',
      null
    );
    Assert.areEqual(200, board.statusCode, board.responseBody.toString());
    Assert.areEqual(projectId, object(board).get('projectId'));
    assertError(
      400,
      ErrorCodes.VALIDATION,
      send('GET', '/v1/projects/' + projectId + '/board?assigneeId=nope', null)
    );

    String path = '/v1/projects/' + projectId + '/workflow';
    Map<String, Object> workflow = object(send('GET', path, null));
    Assert.isNotNull(workflow.get('definition'));
    Assert.areEqual(false, workflow.get('canEdit'), 'viewers cannot edit');

    actingAs = 'ApiOwner';
    Integer version = (Integer) object(send('GET', path, null)).get('version');
    Map<String, Object> definition = (Map<String, Object>) workflow.get(
      'definition'
    );
    assertError(
      409,
      ErrorCodes.CONFLICT,
      send(
        'PUT',
        path,
        new Map<String, Object>{
          'version' => version + 5,
          'definition' => definition
        }
      )
    );
    RestResponse saved = send(
      'PUT',
      path,
      new Map<String, Object>{
        'version' => version,
        'definition' => definition
      }
    );
    Assert.areEqual(200, saved.statusCode, saved.responseBody.toString());
    Assert.areEqual(version + 1, object(saved).get('version'));
  }

  // ---- Work items --------------------------------------------------------------

  private static Map<String, Object> createItem(String title) {
    RestResponse created = send(
      'POST',
      '/v1/work-items',
      new Map<String, Object>{
        'projectId' => project().Id,
        'title' => title,
        'priority' => 'High'
      }
    );
    Assert.areEqual(201, created.statusCode, created.responseBody.toString());
    return object(created);
  }

  @IsTest
  static void itemsAreCreatedReadAndPatched() {
    actingAs = 'ApiMember';
    Map<String, Object> item = createItem('First');
    String id = (String) item.get('id');
    Assert.areEqual('API-1', item.get('key'));

    Map<String, Object> byKey = object(
      send('GET', '/v1/work-items/api-1', null)
    );
    Assert.areEqual(id, ((Map<String, Object>) byKey.get('item')).get('id'));
    Assert.areEqual(true, byKey.get('canEdit'));

    RestResponse patched = send(
      'PATCH',
      '/v1/work-items/' + id,
      new Map<String, Object>{
        'title' => 'Renamed',
        'dueAt' => '2027-01-15T09:00:00Z'
      }
    );
    Assert.areEqual(200, patched.statusCode, patched.responseBody.toString());
    Assert.areEqual('Renamed', object(patched).get('title'));
    Assert.areEqual('High', object(patched).get('priority'), 'untouched');

    RestResponse assigned = send(
      'POST',
      '/v1/work-items/API-1/assign',
      new Map<String, Object>{ 'assigneeId' => user('ApiMember').Id }
    );
    Assert.areEqual(user('ApiMember').Id, object(assigned).get('assigneeId'));
    Assert.areEqual(
      'Renamed',
      object(assigned).get('title'),
      'only the assignee'
    );
    Assert.isNull(
      object(send('POST', '/v1/work-items/' + id + '/assign', null))
        .get('assigneeId'),
      'no assignee = unassign'
    );

    assertError(
      409,
      ErrorCodes.CONFLICT,
      send(
        'PATCH',
        '/v1/work-items/' + id,
        new Map<String, Object>{
          'title' => 'Late',
          'lastModifiedAt' => '2020-01-01T00:00:00Z'
        }
      )
    );
  }

  @IsTest
  static void itemsAreMovedArchivedRestoredAndListed() {
    actingAs = 'ApiMember';
    String id = (String) createItem('Mover').get('id');
    String path = '/v1/work-items/' + id;

    RestResponse moved = send(
      'POST',
      path + '/move',
      new Map<String, Object>{ 'statusKey' => 'IN_PROGRESS' }
    );
    Assert.areEqual(200, moved.statusCode, moved.responseBody.toString());
    Assert.areEqual('IN_PROGRESS', object(moved).get('statusKey'));

    Map<String, Object> listed = object(
      send(
        'GET',
        '/v1/work-items?projectId=' +
          project().Id +
          '&statusKey=IN_PROGRESS&limit=5',
        null
      )
    );
    Assert.areEqual(1, ((List<Object>) listed.get('items')).size());

    Map<String, Object> preview = object(
      send('POST', path + '/archive?preview=true', null)
    );
    Assert.areEqual(false, preview.get('archived'));
    Assert.areEqual(0, preview.get('subtaskCount'));
    Assert.areEqual(
      true,
      object(send('POST', path + '/archive', null)).get('archived')
    );
    Assert.isTrue(
      [SELECT Is_Archived__c FROM Work_Item__c WHERE Id = :id WITH SYSTEM_MODE]
      .Is_Archived__c
    );
    RestResponse restored = send('POST', path + '/restore', null);
    Assert.areEqual(200, restored.statusCode, restored.responseBody.toString());
    Assert.isFalse(
      [SELECT Is_Archived__c FROM Work_Item__c WHERE Id = :id WITH SYSTEM_MODE]
      .Is_Archived__c
    );

    RestResponse activity = send('GET', path + '/activity?limit=10', null);
    Assert.areEqual(200, activity.statusCode, activity.responseBody.toString());
    Assert.isTrue(object(activity).containsKey('entries'));
  }

  @IsTest
  static void badPatchBodiesAreValidationErrors() {
    actingAs = 'ApiMember';
    String path = '/v1/work-items/' + createItem('Strict').get('id');
    for (
      Object body : new List<Object>{
        '',
        '{"title":',
        new Map<String, Object>{ 'dueAt' => 'soon' },
        new Map<String, Object>{ 'assigneeId' => 'nobody' }
      }
    ) {
      assertError(400, ErrorCodes.VALIDATION, send('PATCH', path, body));
    }
    Assert.areEqual(
      'Strict',
      [SELECT Title__c FROM Work_Item__c WHERE Name = 'API-1' WITH SYSTEM_MODE]
      .Title__c,
      'nothing saved'
    );
  }

  @IsTest
  static void itemAccessFollowsTheRoles() {
    actingAs = 'ApiMember';
    String id = (String) createItem('Guarded').get('id');

    actingAs = 'ApiViewer';
    Assert.areEqual(200, send('GET', '/v1/work-items/' + id, null).statusCode);
    assertError(
      403,
      ErrorCodes.FORBIDDEN,
      send(
        'PATCH',
        '/v1/work-items/' + id,
        new Map<String, Object>{ 'title' => 'No' }
      )
    );

    actingAs = 'ApiOutsider';
    assertError(
      404,
      ErrorCodes.NOT_FOUND,
      send('GET', '/v1/work-items/' + id, null)
    );
    assertError(
      404,
      ErrorCodes.NOT_FOUND,
      send('GET', '/v1/work-items/API-1', null)
    );
    assertError(
      400,
      ErrorCodes.VALIDATION,
      send('PATCH', '/v1/work-items/' + id, '[1]')
    );
  }

  @IsTest
  static void aKeyInTwoWorkspacesIsAmbiguous() {
    createItem('In the first workspace'); // API-1
    Map<String, Object> second = object(
      send('POST', '/v1/workspaces', new Map<String, Object>{ 'name' => 'Two' })
    );
    RestResponse project = send(
      'POST',
      '/v1/projects',
      new Map<String, Object>{
        'workspaceId' => second.get('id'),
        'name' => 'Same prefix',
        'keyPrefix' => 'API'
      }
    );
    Assert.areEqual(201, project.statusCode, project.responseBody.toString());
    RestResponse created = send(
      'POST',
      '/v1/work-items',
      new Map<String, Object>{
        'projectId' => object(project).get('id'),
        'title' => 'In the second workspace'
      }
    );
    Assert.areEqual('API-1', object(created).get('key'));

    RestResponse ambiguous = send('GET', '/v1/work-items/API-1', null);
    assertError(400, ErrorCodes.VALIDATION, ambiguous);
    Map<String, Object> details = (Map<String, Object>) object(ambiguous)
      .get('details');
    Assert.areEqual(2, ((List<Object>) details.get('itemIds')).size());
    Assert.areEqual(
      200,
      send('GET', '/v1/work-items/' + object(created).get('id'), null)
        .statusCode,
      'the ID still works'
    );
  }
}
