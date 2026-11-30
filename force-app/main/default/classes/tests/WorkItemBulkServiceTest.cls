/**
 * WorkItemBulkService request checks: each failing row names its rowIndex and nothing is
 * saved. Team BLK; items are created as BlkMember.
 */
@IsTest
private class WorkItemBulkServiceTest {
  @TestSetup
  static void setup() {
    Project__c project = PmimpTestData.createTeamProject('Blk', 'BLK');
    PmimpTestData.createItems(
      [SELECT Id FROM User WHERE LastName = 'BlkMember' WITH SYSTEM_MODE],
      project,
      new List<String>{ 'TODO', 'TODO' }
    );
  }

  private static User member() {
    return [SELECT Id FROM User WHERE LastName = 'BlkMember' WITH SYSTEM_MODE];
  }

  private static List<Work_Item__c> items() {
    return [
      SELECT Id, Project__c, LastModifiedDate
      FROM Work_Item__c
      WHERE Project__r.Key_Prefix__c = 'BLK'
      WITH SYSTEM_MODE
      ORDER BY Name
    ];
  }

  private static MoveRequest move(Id itemId, String statusKey) {
    MoveRequest request = new MoveRequest();
    request.itemId = itemId;
    request.statusKey = statusKey;
    return request;
  }

  // Runs a move as BlkMember and returns the error.
  private static PmimpException moveFailure(List<MoveRequest> requests) {
    PmimpException error;
    System.runAs(member()) {
      try {
        WorkItemBulkService.instance.moveItems(requests);
        Assert.fail('the move should fail');
      } catch (PmimpException e) {
        error = e;
      }
    }
    return error;
  }

  private static void assertRow(
    String code,
    Integer rowIndex,
    PmimpException error
  ) {
    Assert.areEqual(code, error.getCode(), error.getMessage());
    Assert.areEqual(rowIndex, error.getDetails().get('rowIndex'));
  }

  @IsTest
  static void badMoveRequestsNameTheirRow() {
    List<Work_Item__c> items = items();
    assertRow(
      ErrorCodes.VALIDATION,
      1,
      moveFailure(
        new List<MoveRequest>{
          move(items[0].Id, 'DONE'),
          move(items[1].Id, ' ')
        }
      )
    );
    assertRow(
      ErrorCodes.VALIDATION,
      1,
      moveFailure(
        new List<MoveRequest>{
          move(items[0].Id, 'DONE'),
          move(items[0].Id, 'IN_PROGRESS')
        }
      )
    );
    MoveRequest stale = move(items[1].Id, 'DONE');
    stale.lastModifiedAt = items[1].LastModifiedDate.addMinutes(-5);
    assertRow(
      ErrorCodes.CONFLICT,
      1,
      moveFailure(new List<MoveRequest>{ move(items[0].Id, 'DONE'), stale })
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Status_Key__c = 'DONE'
        WITH SYSTEM_MODE
      ],
      'nothing saved'
    );
  }

  @IsTest
  static void createChecksParentsAndProjects() {
    List<Work_Item__c> items = items();
    ItemInput inProgress = new ItemInput();
    inProgress.projectId = items[0].Project__c;
    inProgress.title = 'Started';
    inProgress.statusKey = 'IN_PROGRESS';
    ItemInput orphan = new ItemInput();
    orphan.parentId = items[0].Project__c; // not an item
    orphan.title = 'Orphan';
    ItemInput nowhere = new ItemInput();
    nowhere.projectId = items[0].Id; // not a project
    nowhere.title = 'Nowhere';

    System.runAs(member()) {
      Assert.isTrue(WorkItemBulkService.instance.createItems(null).isEmpty());
      Assert.isTrue(
        WorkItemBulkService.instance.assignItems(new List<ItemInput>())
          .isEmpty()
      );
      Assert.areEqual(
        'IN_PROGRESS',
        WorkItemBulkService.instance.createItems(
            new List<ItemInput>{ inProgress }
          )[0]
          .statusKey
      );
      for (ItemInput input : new List<ItemInput>{ orphan, nowhere }) {
        try {
          WorkItemBulkService.instance.createItems(
            new List<ItemInput>{ inProgress, input }
          );
          Assert.fail('should fail');
        } catch (NotFoundException e) {
          Assert.areEqual(1, e.getDetails().get('rowIndex'));
        }
      }
    }
  }

  @IsTest
  static void unexpectedActionErrorsAreLogged() {
    Integer zero = 0;
    InvocableErrors.ActionException error;
    Test.startTest();
    try {
      Integer broken = 1 / zero;
      Assert.fail('should divide by zero: ' + broken);
    } catch (MathException e) {
      error = InvocableErrors.toActionException('BulkTest', e);
    }
    Test.stopTest();
    Assert.isTrue(error.getMessage().startsWith('[INTERNAL_ERROR]'));
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Log__c WHERE Source__c = 'BulkTest' WITH SYSTEM_MODE]
    );
  }

  @IsTest
  static void viewersCannotAssign() {
    AssignWorkItemAction.Request request = new AssignWorkItemAction.Request();
    request.workItemId = items()[0].Id;
    User viewer = [
      SELECT Id
      FROM User
      WHERE LastName = 'BlkViewer'
      WITH SYSTEM_MODE
    ];
    System.runAs(viewer) {
      try {
        AssignWorkItemAction.assignItems(
          new List<AssignWorkItemAction.Request>{ request }
        );
        Assert.fail('viewers may not assign');
      } catch (InvocableErrors.ActionException e) {
        Assert.isTrue(e.getMessage().startsWith('[FORBIDDEN]'), e.getMessage());
      }
    }
  }
}
