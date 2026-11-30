/**
 * Activity log end to end: tracked saves publish Activity_Event__e, the subscriber writes
 * Activity_Log__c and shares it Read to the workspace's Viewers; retries, giving up, and
 * chunked payloads. Project LOG (Simple workflow).
 *
 * The saves run outside System.runAs, in explicit system mode: in Apex tests, events
 * published inside runAs are never delivered (Publish After Commit). Who may read the
 * rows is still checked as the users themselves.
 */
@IsTest
private class ActivityLogTest {
  @TestSetup
  static void setup() {
    PmimpTestData.createTeamProject('Log', 'LOG');
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId() {
    return [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'LOG'
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  private static Work_Item__c insertItem() {
    Work_Item__c item = new Work_Item__c(
      Title__c = 'Logged',
      Project__c = projectId()
    );
    Database.insert(item, System.AccessLevel.SYSTEM_MODE);
    return item;
  }

  private static List<Activity_Log__c> logsOf(Id itemId) {
    return [
      SELECT
        Action__c,
        Field_Name__c,
        Old_Value__c,
        New_Value__c,
        Actor__c,
        Workspace__c,
        Project__c,
        Object_Type__c,
        Transaction_Id__c,
        Unique_Key__c
      FROM Activity_Log__c
      WHERE Work_Item__c = :itemId
      WITH SYSTEM_MODE
      ORDER BY Occurred_At__c, Name
    ];
  }

  private static Integer visibleLogs(String lastName, Id itemId) {
    Integer count;
    System.runAs(user(lastName)) {
      count = [
        SELECT COUNT()
        FROM Activity_Log__c
        WHERE Work_Item__c = :itemId
        WITH USER_MODE
      ];
    }
    return count;
  }

  @IsTest
  static void savesOfAnItemAreLogged() {
    Test.startTest();
    Work_Item__c item = insertItem();
    Database.update(
      new Work_Item__c(Id = item.Id, Status_Key__c = 'IN_PROGRESS'),
      System.AccessLevel.SYSTEM_MODE
    );
    Test.stopTest(); // delivers the after-commit events

    List<Activity_Log__c> logs = logsOf(item.Id);
    Assert.areEqual(2, logs.size(), String.valueOf(logs));
    Assert.areEqual('Created', logs[0].Action__c);
    Assert.areEqual('Work_Item', logs[0].Object_Type__c);
    Assert.areEqual(UserInfo.getUserId(), logs[0].Actor__c);
    Assert.areEqual(projectId(), logs[0].Project__c);
    Assert.isNotNull(logs[0].Workspace__c);
    Assert.areEqual('Status_Changed', logs[1].Action__c);
    Assert.areEqual('TODO', logs[1].Old_Value__c);
    Assert.areEqual('IN_PROGRESS', logs[1].New_Value__c);
    Assert.areEqual(
      logs[1].Transaction_Id__c + ':' + item.Id + ':Status_Key__c',
      logs[1].Unique_Key__c
    );
  }

  @IsTest
  static void viewersReadTheLogOutsidersDoNot() {
    Test.startTest();
    Work_Item__c item = insertItem();
    Test.stopTest();
    Assert.areEqual(1, visibleLogs('LogViewer', item.Id), 'shared to Viewers');
    Assert.areEqual(
      1,
      visibleLogs('LogMember', item.Id),
      'Editors are Viewers too'
    );
    Assert.areEqual(0, visibleLogs('LogOutsider', item.Id));
  }

  @IsTest
  static void aRetriedEventIsWrittenOnce() {
    ActivityEventTriggerHandler.simulatedFailures = 1;
    Test.startTest();
    Work_Item__c item = insertItem();
    Test.stopTest(); // first delivery fails; the bus keeps the event for a retry
    Assert.areEqual(0, logsOf(item.Id).size());
    Test.getEventBus().deliver(); // retried
    Assert.areEqual(1, logsOf(item.Id).size());
  }

  @IsTest
  static void aBatchThatKeepsFailingIsLoggedAndSkipped() {
    ActivityEventTriggerHandler.simulatedFailures = 99;
    Test.startTest();
    Work_Item__c item = insertItem();
    Test.stopTest(); // first attempt
    for (
      Integer retry = 1;
      retry <= ActivityEventTriggerHandler.MAX_RETRIES;
      retry++
    ) {
      Test.getEventBus().deliver();
    }
    Test.getEventBus().deliver(); // the Log_Event__e of the error
    Assert.areEqual(0, logsOf(item.Id).size());
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Log__c
        WHERE
          Source__c = 'ActivityEventTriggerHandler.afterInsert'
          AND Type__c = 'Error'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void largeSavesAreSplitIntoSeveralEvents() {
    ActivityPublisher.maxPayloadLength = 400;
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < 5; i++) {
      items.add(
        new Work_Item__c(Title__c = 'Bulk ' + i, Project__c = projectId())
      );
    }
    Test.startTest();
    Database.insert(items, System.AccessLevel.SYSTEM_MODE);
    Test.stopTest();
    Assert.areEqual(
      5,
      [
        SELECT COUNT()
        FROM Activity_Log__c
        WHERE Work_Item__c IN :items
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void projectAndMemberChangesAreLogged() {
    Id projectId = projectId();
    Workspace_Member__c member = [
      SELECT Id
      FROM Workspace_Member__c
      WHERE User__r.LastName = 'LogViewer'
      WITH SYSTEM_MODE
    ];
    Test.startTest();
    Database.update(
      new Workspace_Member__c(Id = member.Id, Role__c = 'Member'),
      System.AccessLevel.SYSTEM_MODE
    );
    Database.update(
      new Project__c(Id = projectId, Is_Archived__c = true),
      System.AccessLevel.SYSTEM_MODE
    );
    Test.stopTest();
    Assert.areEqual(
      'Archived',
      [
        SELECT Action__c
        FROM Activity_Log__c
        WHERE Record_Id__c = :projectId AND Field_Name__c = 'Is_Archived__c'
        WITH SYSTEM_MODE
      ]
      .Action__c
    );
    Activity_Log__c roleChange = [
      SELECT Old_Value__c, New_Value__c, Object_Type__c
      FROM Activity_Log__c
      WHERE Record_Id__c = :member.Id AND Field_Name__c = 'Role__c'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Viewer', roleChange.Old_Value__c);
    Assert.areEqual('Member', roleChange.New_Value__c);
    Assert.areEqual('Workspace_Member', roleChange.Object_Type__c);
  }
}
