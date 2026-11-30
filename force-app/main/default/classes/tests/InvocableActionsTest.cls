/**
 * Flow actions: each passes all requests to one service call (200 records = one bulk
 * operation) and fails as a whole with "[CODE] message (request n)". Team INV.
 */
@IsTest
private class InvocableActionsTest {
  @TestSetup
  static void setup() {
    PmimpTestData.createTeamProject('Inv', 'INV');
  }

  private static User user(String lastName) {
    return [
      SELECT Id
      FROM User
      WHERE LastName = :lastName
      WITH SYSTEM_MODE
    ];
  }

  private static Id projectId() {
    return [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'INV'
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  private static List<CreateWorkItemAction.Request> newItems(Integer count) {
    List<CreateWorkItemAction.Request> requests = new List<CreateWorkItemAction.Request>();
    Id projectId = projectId();
    for (Integer i = 0; i < count; i++) {
      CreateWorkItemAction.Request request = new CreateWorkItemAction.Request();
      request.projectId = projectId;
      request.title = 'Item ' + i;
      requests.add(request);
    }
    return requests;
  }

  private static List<Id> createAs(String lastName, Integer count) {
    List<CreateWorkItemAction.Request> requests = newItems(count);
    List<Id> ids = new List<Id>();
    System.runAs(user(lastName)) {
      for (
        CreateWorkItemAction.Result result : CreateWorkItemAction.createItems(
          requests
        )
      ) {
        ids.add(result.workItemId);
      }
    }
    return ids;
  }

  private static String failureOf(String lastName, Callable action) {
    String message;
    System.runAs(user(lastName)) {
      try {
        action.call(null, null);
        Assert.fail('the action should fail');
      } catch (InvocableErrors.ActionException e) {
        message = e.getMessage();
      }
    }
    return message;
  }

  // Runs one action with fixed requests, as a Callable for failureOf.
  private class Run implements Callable {
    private final String action;
    private final Object requests;

    Run(String action, Object requests) {
      this.action = action;
      this.requests = requests;
    }

    /**
     * @description Runs the action.
     * @param name unused
     * @param args unused
     * @return the action's results
     */
    public Object call(String name, Map<String, Object> args) {
      switch on action {
        when 'create' {
          return CreateWorkItemAction.createItems(
            (List<CreateWorkItemAction.Request>) requests
          );
        }
        when 'move' {
          return MoveWorkItemAction.moveItems(
            (List<MoveWorkItemAction.Request>) requests
          );
        }
        when else {
          return AddWorkspaceMemberAction.addMembers(
            (List<AddWorkspaceMemberAction.Request>) requests
          );
        }
      }
    }
  }

  @IsTest
  static void twoHundredItemsAreOneBulkCreate() {
    List<CreateWorkItemAction.Request> requests = newItems(200);
    List<CreateWorkItemAction.Result> results;
    Integer queries;
    Test.startTest();
    System.runAs(user('InvMember')) {
      results = CreateWorkItemAction.createItems(requests);
      queries = Limits.getQueries();
    }
    Test.stopTest();

    Assert.areEqual(200, results.size());
    Assert.areEqual('INV-1', results[0].key, 'request order kept');
    Assert.areEqual('INV-200', results[199].key);
    Assert.isTrue(
      queries < 40,
      'bulk, not per record: ' + queries + ' queries'
    );
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Project__c = :projectId()
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void itemsAreMovedAndAssignedInBulk() {
    List<Id> ids = createAs('InvMember', 50);
    User member = user('InvMember');
    List<MoveWorkItemAction.Request> moves = new List<MoveWorkItemAction.Request>();
    List<AssignWorkItemAction.Request> assignments = new List<AssignWorkItemAction.Request>();
    for (Id itemId : ids) {
      MoveWorkItemAction.Request move = new MoveWorkItemAction.Request();
      move.workItemId = itemId;
      move.statusKey = 'IN_PROGRESS';
      moves.add(move);
      AssignWorkItemAction.Request assignment = new AssignWorkItemAction.Request();
      assignment.workItemId = itemId;
      assignment.assigneeId = member.Id;
      assignments.add(assignment);
    }
    List<MoveWorkItemAction.Result> moved;
    List<AssignWorkItemAction.Result> assigned;
    Test.startTest();
    System.runAs(user('InvMember')) {
      moved = MoveWorkItemAction.moveItems(moves);
      assigned = AssignWorkItemAction.assignItems(assignments);
    }
    Test.stopTest();

    Assert.areEqual(50, moved.size());
    Assert.areEqual('IN_PROGRESS', moved[49].statusKey);
    Assert.areEqual('IN_PROGRESS', moved[0].statusCategory);
    Assert.areEqual(user('InvMember').Id, assigned[0].assigneeId);
    Assert.areEqual(
      50,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE
          Status_Key__c = 'IN_PROGRESS'
          AND Assignee__c = :user('InvMember').Id
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void anAssignmentWithoutAssigneeUnassigns() {
    Id itemId = createAs('InvMember', 1)[0];
    Database.update(
      new Work_Item__c(Id = itemId, Assignee__c = user('InvMember').Id),
      System.AccessLevel.SYSTEM_MODE
    );
    AssignWorkItemAction.Request request = new AssignWorkItemAction.Request();
    request.workItemId = itemId;
    System.runAs(user('InvMember')) {
      AssignWorkItemAction.assignItems(
        new List<AssignWorkItemAction.Request>{ request }
      );
    }
    Assert.isNull(
      [SELECT Assignee__c FROM Work_Item__c WHERE Id = :itemId WITH SYSTEM_MODE]
      .Assignee__c
    );
  }

  @IsTest
  static void aSubtaskTakesItsParentsProject() {
    Id parentId = createAs('InvMember', 1)[0];
    CreateWorkItemAction.Request request = new CreateWorkItemAction.Request();
    request.parentId = parentId;
    request.title = 'Child';
    CreateWorkItemAction.Result result;
    System.runAs(user('InvMember')) {
      result = CreateWorkItemAction.createItems(
        new List<CreateWorkItemAction.Request>{ request }
      )[0];
    }
    Work_Item__c child = [
      SELECT Project__c, Parent__c
      FROM Work_Item__c
      WHERE Id = :result.workItemId
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(projectId(), child.Project__c);
    Assert.areEqual(parentId, child.Parent__c);
  }

  @IsTest
  static void errorsFailTheWholeCallWithCodeAndRequestNumber() {
    String viewer = failureOf('InvViewer', new Run('create', newItems(2)));
    Assert.isTrue(viewer.startsWith('[FORBIDDEN]'), viewer);

    List<CreateWorkItemAction.Request> noProject = newItems(2);
    noProject[1].projectId = null;
    String missing = failureOf('InvMember', new Run('create', noProject));
    Assert.isTrue(missing.startsWith('[VALIDATION]'), missing);
    Assert.isTrue(missing.endsWith('(request 2)'), missing);

    List<Id> ids = createAs('InvMember', 2);
    List<MoveWorkItemAction.Request> moves = new List<MoveWorkItemAction.Request>();
    for (
      String statusKey : new List<String>{ 'IN_PROGRESS', 'NO_SUCH_STATUS' }
    ) {
      MoveWorkItemAction.Request move = new MoveWorkItemAction.Request();
      move.workItemId = ids[moves.size()];
      move.statusKey = statusKey;
      moves.add(move);
    }
    String badStatus = failureOf('InvMember', new Run('move', moves));
    Assert.isTrue(badStatus.endsWith('(request 2)'), badStatus);
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Id IN :ids AND Status_Key__c = 'IN_PROGRESS'
        WITH SYSTEM_MODE
      ],
      'nothing saved'
    );

    String outsider = failureOf('InvOutsider', new Run('move', moves));
    Assert.isTrue(outsider.startsWith('[NOT_FOUND]'), outsider);
  }

  @IsTest
  static void membersAreAddedWithMemberAsTheDefaultRole() {
    Id workspaceId = [
      SELECT Workspace__c
      FROM Project__c
      WHERE Id = :projectId()
      WITH SYSTEM_MODE
    ]
    .Workspace__c;
    AddWorkspaceMemberAction.Request request = new AddWorkspaceMemberAction.Request();
    request.workspaceId = workspaceId;
    request.userId = user('InvOutsider').Id;
    List<AddWorkspaceMemberAction.Request> requests = new List<AddWorkspaceMemberAction.Request>{
      request
    };
    AddWorkspaceMemberAction.Result result;
    System.runAs(user('InvOwner')) {
      result = AddWorkspaceMemberAction.addMembers(requests)[0];
    }
    Assert.areEqual(
      'Member',
      [
        SELECT Role__c
        FROM Workspace_Member__c
        WHERE Id = :result.memberId
        WITH SYSTEM_MODE
      ]
      .Role__c
    );
    String again = failureOf('InvOwner', new Run('member', requests));
    Assert.isTrue(again.startsWith('[VALIDATION]'), again);
    Assert.isTrue(again.endsWith('(request 1)'), again);
  }
}
