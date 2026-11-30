/**
 * Moving cards: WorkItemController.moveItem -> WorkItemService.move -> PositionService.
 * Project MOV (Simple workflow): TODO = MOV-1 (1), MOV-2 (2), MOV-3 (3);
 * IN_PROGRESS = MOV-4 (1), MOV-5 (2).
 */
// One small test per behaviour; the class total is their sum.
@SuppressWarnings('PMD.CyclomaticComplexity')
@IsTest
private class MoveTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('MovOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('MovMember', PmimpTestData.USER);
    User viewer = PmimpTestData.createUser('MovViewer', PmimpTestData.USER);
    PmimpTestData.createUser('MovOutsider', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Move');
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member'),
          new MembershipService.NewMember(ws.Id, viewer.Id, 'Viewer')
        }
      );
    }
    PmimpTestData.syncMemberGroups(
      new Map<Id, Workspace_Member__c>(
          [
            SELECT Id
            FROM Workspace_Member__c
            WHERE Workspace__c = :ws.Id
            WITH SYSTEM_MODE
          ]
        )
        .keySet()
    );
    Project__c project = PmimpTestData.createProject(owner, ws.Id, 'MOV');
    PmimpTestData.createItems(
      owner,
      project,
      new List<String>{ 'TODO', 'TODO', 'TODO', 'IN_PROGRESS', 'IN_PROGRESS' }
    );
  }

  // ---- helpers ------------------------------------------------------------------

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Work_Item__c item(String key) {
    return [
      SELECT
        Id,
        Status_Key__c,
        Status_Category__c,
        Position__c,
        LastModifiedDate
      FROM Work_Item__c
      WHERE Name = :key
      WITH SYSTEM_MODE
    ];
  }

  // Mirrors the request's four fields, so tests read like the move they describe.
  @SuppressWarnings('PMD.ExcessiveParameterList')
  private static MoveRequest request(
    String key,
    String status,
    String afterKey,
    String beforeKey
  ) {
    MoveRequest request = new MoveRequest();
    request.itemId = item(key).Id;
    request.statusKey = status;
    request.afterItemId = afterKey == null ? null : item(afterKey).Id;
    request.beforeItemId = beforeKey == null ? null : item(beforeKey).Id;
    return request;
  }

  private static WorkItemDto move(String lastName, MoveRequest request) {
    WorkItemDto moved;
    System.runAs(user(lastName)) {
      moved = WorkItemController.moveItem(request);
    }
    return moved;
  }

  // Error code of a failing move, or null when it succeeds.
  private static String codeOf(String lastName, MoveRequest request) {
    try {
      move(lastName, request);
      return null;
    } catch (AuraHandledException e) {
      return (String) ((Map<String, Object>) JSON.deserializeUntyped(
          e.getMessage()
        ))
        .get('code');
    }
  }

  private static List<String> column(String status) {
    List<String> keys = new List<String>();
    for (Work_Item__c row : [
      SELECT Name
      FROM Work_Item__c
      WHERE
        Project__r.Key_Prefix__c = 'MOV'
        AND Status_Key__c = :status
        AND Is_Archived__c = FALSE
      WITH SYSTEM_MODE
      ORDER BY Position__c, Id
    ]) {
      keys.add(row.Name);
    }
    return keys;
  }

  // Writes positions directly (sets up a crowded column).
  private static void forcePosition(String key, Decimal position) {
    BypassService.bypass('WorkItemTriggerHandler');
    Database.update(
      new Work_Item__c(Id = item(key).Id, Position__c = position),
      System.AccessLevel.SYSTEM_MODE
    );
    BypassService.clearBypass('WorkItemTriggerHandler');
  }

  // ---- placing ------------------------------------------------------------------------

  @IsTest
  static void aCardGoesBetweenItsNeighbours() {
    WorkItemDto moved = move(
      'MovMember',
      request('MOV-3', null, 'MOV-1', 'MOV-2')
    );
    Assert.areEqual(1.5, moved.position);
    Assert.areEqual(
      new List<String>{ 'MOV-1', 'MOV-3', 'MOV-2' },
      column('TODO')
    );
  }

  @IsTest
  static void aCardGoesToTheTopOrTheBottom() {
    Assert.areEqual(
      0,
      move('MovMember', request('MOV-3', null, null, 'MOV-1')).position
    );
    Assert.areEqual(
      3, // MOV-2 is last at 2
      move('MovMember', request('MOV-1', null, 'MOV-2', null)).position
    );
    Assert.areEqual(
      new List<String>{ 'MOV-3', 'MOV-2', 'MOV-1' },
      column('TODO')
    );
  }

  @IsTest
  static void aCardMovesToAnotherColumn() {
    WorkItemDto moved = move(
      'MovMember',
      request('MOV-2', 'IN_PROGRESS', 'MOV-4', 'MOV-5')
    );
    Assert.areEqual('IN_PROGRESS', moved.statusKey);
    Assert.areEqual('IN_PROGRESS', moved.statusCategory);
    Assert.areEqual(1.5, moved.position);
    Assert.areEqual(
      new List<String>{ 'MOV-4', 'MOV-2', 'MOV-5' },
      column('IN_PROGRESS')
    );
    Assert.areEqual(new List<String>{ 'MOV-1', 'MOV-3' }, column('TODO'));
  }

  @IsTest
  static void noNeighboursMeansTheBottom() {
    move('MovMember', request('MOV-4', 'DONE', null, null));
    Assert.areEqual(1, item('MOV-4').Position__c, 'empty column');
    move('MovMember', request('MOV-5', 'DONE', null, null));
    Assert.areEqual(2, item('MOV-5').Position__c);
  }

  // ---- conflicts ----------------------------------------------------------------------

  @IsTest
  static void neighboursThatAreNotAdjacentAreAConflict() {
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-5', 'TODO', 'MOV-1', 'MOV-3')),
      'MOV-2 sits between them'
    );
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-5', 'TODO', 'MOV-2', 'MOV-1')),
      'wrong order'
    );
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-5', 'TODO', 'MOV-1', null)),
      'MOV-1 is not the last'
    );
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-5', 'TODO', null, 'MOV-3')),
      'MOV-3 is not the first'
    );
  }

  @IsTest
  static void neighboursMustBeOtherActiveCardsOfTheTargetColumn() {
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-1', 'TODO', 'MOV-4', null)),
      'another column'
    );
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-1', 'TODO', 'MOV-1', null)),
      'itself'
    );
    System.runAs(user('MovOwner')) {
      update new Work_Item__c(Id = item('MOV-3').Id, Is_Archived__c = true);
    }
    Assert.areEqual(
      ErrorCodes.CONFLICT,
      codeOf('MovMember', request('MOV-1', 'TODO', 'MOV-3', null)),
      'archived'
    );
  }

  @IsTest
  static void aChangeSinceLoadingIsAConflict() {
    MoveRequest stale = request('MOV-1', null, 'MOV-3', null);
    stale.lastModifiedAt = item('MOV-1').LastModifiedDate.addSeconds(-60);
    Assert.areEqual(ErrorCodes.CONFLICT, codeOf('MovMember', stale));

    MoveRequest current = request('MOV-1', null, 'MOV-3', null);
    current.lastModifiedAt = item('MOV-1').LastModifiedDate;
    Assert.isNull(codeOf('MovMember', current));
  }

  // ---- rules from the trigger and roles ------------------------------------------------

  @IsTest
  static void theWorkflowStillDecides() {
    Assert.areEqual(
      ErrorCodes.INVALID_TRANSITION,
      codeOf('MovMember', request('MOV-1', 'DONE', null, null)),
      'TODO -> DONE skips IN_PROGRESS'
    );
    Assert.areEqual(
      new List<String>{ 'MOV-1', 'MOV-2', 'MOV-3' },
      column('TODO'),
      'nothing moved'
    );
  }

  @IsTest
  static void viewersAndOutsidersCannotMove() {
    Assert.areEqual(
      ErrorCodes.FORBIDDEN,
      codeOf('MovViewer', request('MOV-1', null, 'MOV-3', null))
    );
    Assert.areEqual(
      ErrorCodes.NOT_FOUND,
      codeOf('MovOutsider', request('MOV-1', null, 'MOV-3', null))
    );
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf('MovMember', new MoveRequest())
    );
    Assert.areEqual(ErrorCodes.VALIDATION, codeOf('MovMember', null));
  }

  @IsTest
  static void reopeningAParentNeedsTheConfirmationFlag() {
    Work_Item__c parent = item('MOV-4');
    Work_Item__c subtask = new Work_Item__c(
      Title__c = 'Subtask',
      Project__c = [
        SELECT Id
        FROM Project__c
        WHERE Key_Prefix__c = 'MOV'
        WITH SYSTEM_MODE
      ]
      .Id,
      Status_Key__c = 'IN_PROGRESS',
      Parent__c = parent.Id
    );
    System.runAs(user('MovOwner')) {
      insert subtask;
      update new Work_Item__c(Id = subtask.Id, Status_Key__c = 'DONE');
      update new Work_Item__c(Id = parent.Id, Status_Key__c = 'DONE');
    }
    MoveRequest reopen = new MoveRequest();
    reopen.itemId = subtask.Id;
    reopen.statusKey = 'IN_PROGRESS';
    Assert.areEqual(
      ErrorCodes.CONFIRMATION_REQUIRED,
      codeOf('MovMember', reopen)
    );

    reopen.confirmParentReopen = true;
    Assert.isNull(codeOf('MovMember', reopen));
    Assert.areEqual(
      'IN_PROGRESS',
      item('MOV-4').Status_Key__c,
      'parent reopened'
    );
    Assert.isFalse(ParentReopen.confirmed, 'flag reset after the move');
  }

  // ---- rebalancing ------------------------------------------------------------------------

  @IsTest
  static void aTinyGapQueuesARenumbering() {
    forcePosition('MOV-2', 1.00001);
    Test.startTest();
    WorkItemDto moved = move(
      'MovMember',
      request('MOV-3', null, 'MOV-1', 'MOV-2')
    );
    Assert.areEqual(1.000005, moved.position);
    Test.stopTest();
    Assert.areEqual(
      new List<String>{ 'MOV-1', 'MOV-3', 'MOV-2' },
      column('TODO')
    );
    Assert.areEqual(1, item('MOV-1').Position__c);
    Assert.areEqual(2, item('MOV-3').Position__c);
    Assert.areEqual(3, item('MOV-2').Position__c);
  }

  @IsTest
  static void noRoomLeftRenumbersAtOnce() {
    forcePosition('MOV-2', 1.000001);
    WorkItemDto moved = move(
      'MovMember',
      request('MOV-3', null, 'MOV-1', 'MOV-2')
    );
    Assert.areEqual(1.5, moved.position, 'renumbered to 1 and 2 first');
    Assert.areEqual(
      new List<String>{ 'MOV-1', 'MOV-3', 'MOV-2' },
      column('TODO')
    );
  }

  private class FailingPositionService implements System.StubProvider {
    /**
     * @description Fails every stubbed call. The parameter list is fixed by
     * System.StubProvider, hence the suppression.
     * @param stubbedObject stub
     * @param stubbedMethodName method name
     * @param returnType return type
     * @param listOfParamTypes parameter types
     * @param listOfParamNames parameter names
     * @param listOfArgs arguments
     * @return never returns
     */
    @SuppressWarnings('PMD.ExcessiveParameterList')
    public Object handleMethodCall(
      Object stubbedObject,
      String stubbedMethodName,
      Type returnType,
      List<Type> listOfParamTypes,
      List<String> listOfParamNames,
      List<Object> listOfArgs
    ) {
      throw new IllegalArgumentException('rebalance failed');
    }
  }

  @IsTest
  static void aFailedRenumberingIsLoggedAndRethrown() {
    PositionService.instance = (PositionService) Test.createStub(
      PositionService.class,
      new FailingPositionService()
    );
    Id projectId = [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'MOV'
      WITH SYSTEM_MODE
    ]
    .Id;
    try {
      new PositionRebalanceQueueable(projectId, 'TODO').execute(null);
      Assert.fail('expected the failure to be rethrown');
    } catch (IllegalArgumentException e) {
      Assert.areEqual('rebalance failed', e.getMessage());
    }
    Test.getEventBus().deliver();
    Log__c log = [
      SELECT Message__c, Record_Id__c
      FROM Log__c
      WHERE Source__c = 'PositionRebalanceQueueable.execute'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('rebalance failed', log.Message__c);
    Assert.areEqual(String.valueOf(projectId), log.Record_Id__c);
  }
}
