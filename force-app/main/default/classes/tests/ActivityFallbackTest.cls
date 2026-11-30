/**
 * Activity log fallback: when Activity_Event__e can't be published the save still works, a
 * Warn is logged, and ActivityLogFallbackQueueable writes the rows directly. Saves run
 * outside System.runAs (see ActivityLogTest).
 */
@IsTest
private class ActivityFallbackTest {
  @TestSetup
  static void setup() {
    PmimpTestData.createTeamProject('Fbk', 'FBK');
  }

  private static Work_Item__c insertItem() {
    Work_Item__c item = new Work_Item__c(
      Title__c = 'Fallback',
      Project__c = [
        SELECT Id
        FROM Project__c
        WHERE Key_Prefix__c = 'FBK'
        WITH SYSTEM_MODE
      ]
      .Id
    );
    Database.insert(item, System.AccessLevel.SYSTEM_MODE);
    return item;
  }

  private class FailingWriter implements System.StubProvider {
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
      throw new IllegalArgumentException('write failed');
    }
  }

  @IsTest
  static void aFailedPublishIsWrittenDirectlyAndWarned() {
    ActivityPublisher.simulatePublishFailure = true;
    Test.startTest();
    Work_Item__c item = insertItem(); // the save itself succeeds
    Test.stopTest(); // runs the fallback queueable
    Test.getEventBus().deliver(); // the Warn's Log_Event__e

    Activity_Log__c row = [
      SELECT Action__c, Actor__c, Workspace__c, Unique_Key__c
      FROM Activity_Log__c
      WHERE Work_Item__c = :item.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Created', row.Action__c);
    Assert.areEqual(UserInfo.getUserId(), row.Actor__c);
    Assert.isNotNull(row.Workspace__c, 'shared like the event path');
    Assert.isTrue(row.Unique_Key__c.endsWith(item.Id + ':Created'));
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Log__c
        WHERE Source__c = 'ActivityPublisher.publish' AND Type__c = 'Warn'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void aSuccessfulPublishNeedsNoFallback() {
    Test.startTest();
    Work_Item__c item = insertItem();
    Test.stopTest(); // delivers the event: the subscriber writes the row
    Test.getEventBus().deliver();
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Activity_Log__c
        WHERE Work_Item__c = :item.Id
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Log__c
        WHERE Source__c = 'ActivityPublisher.publish'
        WITH SYSTEM_MODE
      ],
      'no warning, no fallback'
    );
  }

  @IsTest
  static void aFailedFallbackIsLoggedAndRethrown() {
    ActivityLogWriter.instance = (ActivityLogWriter) Test.createStub(
      ActivityLogWriter.class,
      new FailingWriter()
    );
    ActivityEnvelope envelope = ActivityEnvelope.ofCurrentSave(
      new List<ActivityTracker.Change>()
    );
    try {
      new ActivityLogFallbackQueueable(new List<ActivityEnvelope>{ envelope })
        .execute(null);
      Assert.fail('expected the failure to be rethrown');
    } catch (IllegalArgumentException e) {
      Assert.areEqual('write failed', e.getMessage());
    }
    Test.getEventBus().deliver();
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Log__c
        WHERE
          Source__c = 'ActivityLogFallbackQueueable.execute'
          AND Type__c = 'Error'
        WITH SYSTEM_MODE
      ]
    );
  }
}
