/**
 * Nightly maintenance: old technical logs are purged, lost workspace shares come back,
 * and the job is scheduled once at midnight. Project NMT.
 */
@IsTest
private class NightlyMaintenanceTest {
  @TestSetup
  static void setup() {
    Project__c project = PmimpTestData.createTeamProject('Nmt', 'NMT');
    User owner = [
      SELECT Id
      FROM User
      WHERE LastName = 'NmtOwner'
      WITH SYSTEM_MODE
    ];
    PmimpTestData.createItems(
      owner,
      project,
      new List<String>{ 'TODO', 'TODO', 'TODO' }
    );
  }

  private static List<Work_Item__Share> workspaceShares() {
    return [
      SELECT Id, ParentId, UserOrGroupId, AccessLevel
      FROM Work_Item__Share
      WHERE RowCause = :Schema.Work_Item__Share.RowCause.Workspace_Access__c
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void oldLogsArePurgedRecentOnesKept() {
    Datetime old = Datetime.now().addDays(-(LogPurgeBatch.RETENTION_DAYS + 1));
    Log__c oldLog = new Log__c(Type__c = 'Info', Logged_At__c = old);
    Log__c recentLog = new Log__c(
      Type__c = 'Info',
      Logged_At__c = Datetime.now().addDays(-1)
    );
    Log__c undated = new Log__c(Type__c = 'Warn');
    Database.insert(
      new List<Log__c>{ oldLog, recentLog, undated },
      System.AccessLevel.SYSTEM_MODE
    );
    Test.setCreatedDate(undated.Id, old);

    Test.startTest();
    Database.executeBatch(new LogPurgeBatch(), LogPurgeBatch.SCOPE_SIZE);
    Test.stopTest();

    Set<Id> left = new Map<Id, Log__c>([SELECT Id FROM Log__c WITH SYSTEM_MODE])
      .keySet();
    Assert.isTrue(left.contains(recentLog.Id), 'recent logs stay');
    Assert.isFalse(left.contains(oldLog.Id), 'old logs go');
    Assert.isFalse(
      left.contains(undated.Id),
      'old undated logs go by CreatedDate'
    );
  }

  @IsTest
  static void lostSharesComeBackAndExistingOnesStay() {
    List<Work_Item__Share> original = workspaceShares();
    Assert.areEqual(6, original.size(), 'Editors + Viewers per item');
    Database.delete(
      new List<Work_Item__Share>{ original[0], original[1] },
      System.AccessLevel.SYSTEM_MODE
    );

    Test.startTest();
    Database.executeBatch(
      new SharingRecalcBatch(SharingRecalcBatch.FIRST_OBJECT),
      SharingRecalcBatch.SCOPE_SIZE
    );
    Test.stopTest();

    Set<String> expected = new Set<String>();
    for (Work_Item__Share share : original) {
      expected.add(
        share.ParentId + ':' + share.UserOrGroupId + ':' + share.AccessLevel
      );
    }
    Set<String> actual = new Set<String>();
    for (Work_Item__Share share : workspaceShares()) {
      actual.add(
        share.ParentId + ':' + share.UserOrGroupId + ':' + share.AccessLevel
      );
    }
    Assert.areEqual(expected, actual, 'same shares as before, no duplicates');
  }

  @IsTest
  static void activityLogsGetTheirSharesAndUnknownObjectsAreRejected() {
    Work_Item__c item = [
      SELECT Id, Workspace__c
      FROM Work_Item__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Activity_Log__c log = new Activity_Log__c(
      Workspace__c = item.Workspace__c,
      Work_Item__c = item.Id,
      Action__c = 'Created'
    );
    Database.insert(log, System.AccessLevel.SYSTEM_MODE); // no share yet

    Test.startTest();
    Database.executeBatch(new SharingRecalcBatch('Activity_Log__c'));
    Test.stopTest();

    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Activity_Log__Share
        WHERE
          ParentId = :log.Id
          AND RowCause = :Schema.Activity_Log__Share.RowCause.Workspace_Access__c
        WITH SYSTEM_MODE
      ],
      'shared with the Viewers group'
    );
    try {
      new SharingRecalcBatch('Account');
      Assert.fail('only workspace-shared objects');
    } catch (IllegalArgumentException e) {
      Assert.isTrue(e.getMessage().contains('Account'));
    }
  }

  @IsTest
  static void theJobIsScheduledOnceAtMidnight() {
    Test.startTest();
    Id first = NightlyMaintenanceSchedulable.scheduleDaily();
    Id second = NightlyMaintenanceSchedulable.scheduleDaily();
    CronTrigger job = [
      SELECT CronExpression, CronJobDetail.Name
      FROM CronTrigger
      WHERE Id = :first
      WITH SYSTEM_MODE
    ];
    Test.stopTest(); // runs execute(): both batches are started

    Assert.areEqual(first, second, 'scheduling again keeps the job');
    Assert.areEqual('0 0 0 * * ?', job.CronExpression);
    Assert.areEqual(
      NightlyMaintenanceSchedulable.JOB_NAME,
      job.CronJobDetail.Name
    );
  }
}
