/**
 * ActivityTracker: which changes are logged and how (Tracked_Field__mdt drives it). Mostly
 * in-memory records with made-up IDs: no DML needed to diff old and new values.
 */
@IsTest
private class ActivityTrackerTest {
  private static Integer counter = 0;

  private static final Id WORKSPACE_ID = fakeId(Workspace__c.SObjectType);
  private static final Id PROJECT_ID = fakeId(Project__c.SObjectType);

  private static Id fakeId(Schema.SObjectType type) {
    counter++;
    return Id.valueOf(
      type.getDescribe().getKeyPrefix() +
      String.valueOf(counter).leftPad(12, '0')
    );
  }

  private static Work_Item__c item(Id itemId) {
    return new Work_Item__c(
      Id = itemId,
      Workspace__c = WORKSPACE_ID,
      Project__c = PROJECT_ID,
      Title__c = 'Write docs',
      Status_Key__c = 'TODO',
      Position__c = 1,
      Is_Archived__c = false
    );
  }

  private static List<ActivityTracker.Change> diff(
    SObject oldRecord,
    SObject newRecord
  ) {
    return ActivityTracker.instance.track(
      new List<SObject>{ newRecord },
      new Map<Id, SObject>{ oldRecord.Id => oldRecord }
    );
  }

  private static List<String> actions(List<ActivityTracker.Change> changes) {
    List<String> actions = new List<String>();
    for (ActivityTracker.Change change : changes) {
      actions.add(change.action + ':' + change.fieldName);
    }
    actions.sort();
    return actions;
  }

  @IsTest
  static void anInsertIsCreatedWithItsContext() {
    Work_Item__c created = item(fakeId(Work_Item__c.SObjectType));
    List<ActivityTracker.Change> changes = ActivityTracker.instance.track(
      new List<SObject>{ created },
      null
    );
    Assert.areEqual(1, changes.size());
    ActivityTracker.Change change = changes[0];
    Assert.areEqual('Created', change.action);
    Assert.areEqual('Work_Item', change.objectType);
    Assert.areEqual(created.Id, change.recordId);
    Assert.areEqual(WORKSPACE_ID, change.workspaceId);
    Assert.areEqual(PROJECT_ID, change.projectId);
    Assert.areEqual(created.Id, change.workItemId);
    Assert.isNull(change.fieldName);
  }

  @IsTest
  static void fieldChangesGetTheirActions() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c oldRecord = item(itemId);
    Work_Item__c newRecord = item(itemId);
    newRecord.Title__c = 'Write the docs';
    newRecord.Assignee__c = UserInfo.getUserId();
    newRecord.Priority__c = 'High';
    List<ActivityTracker.Change> changes = diff(oldRecord, newRecord);
    Assert.areEqual(
      new List<String>{
        'Assigned:Assignee__c',
        'Updated:Priority__c',
        'Updated:Title__c'
      },
      actions(changes)
    );
    for (ActivityTracker.Change change : changes) {
      if (change.fieldName == 'Title__c') {
        Assert.areEqual('Write docs', change.oldValue);
        Assert.areEqual('Write the docs', change.newValue);
      }
    }
  }

  @IsTest
  static void aColumnMoveIsOneStatusChange() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c newRecord = item(itemId);
    newRecord.Status_Key__c = 'DONE';
    newRecord.Position__c = 4;
    Assert.areEqual(
      new List<String>{ 'Status_Changed:Status_Key__c' },
      actions(diff(item(itemId), newRecord))
    );

    Work_Item__c reordered = item(itemId);
    reordered.Position__c = 0.5;
    Assert.areEqual(
      new List<String>{ 'Moved:Position__c' },
      actions(diff(item(itemId), reordered)),
      'a move inside the column'
    );
  }

  @IsTest
  static void archiveAndRestore() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c archived = item(itemId);
    archived.Is_Archived__c = true;
    Assert.areEqual(
      new List<String>{ 'Archived:Is_Archived__c' },
      actions(diff(item(itemId), archived))
    );
    Assert.areEqual(
      new List<String>{ 'Restored:Is_Archived__c' },
      actions(diff(archived, item(itemId)))
    );
  }

  @IsTest
  static void untrackedAndUnchangedFieldsAreNotLogged() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c newRecord = item(itemId);
    newRecord.Completed_At__c = Datetime.now(); // not tracked
    Assert.isTrue(diff(item(itemId), newRecord).isEmpty());
    Assert.isTrue(diff(item(itemId), item(itemId)).isEmpty());
  }

  @IsTest
  static void aCaseOnlyChangeIsAChange() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c newRecord = item(itemId);
    newRecord.Title__c = 'WRITE DOCS';
    Assert.areEqual(1, diff(item(itemId), newRecord).size());
  }

  @IsTest
  static void valuesAreTextWithUtcDatetimes() {
    Id itemId = fakeId(Work_Item__c.SObjectType);
    Work_Item__c newRecord = item(itemId);
    newRecord.Due_At__c = Datetime.newInstanceGmt(2027, 1, 15, 9, 30, 0);
    newRecord.Description__c = 'x'.repeat(40000);
    Map<String, ActivityTracker.Change> byField = new Map<String, ActivityTracker.Change>();
    for (ActivityTracker.Change change : diff(item(itemId), newRecord)) {
      byField.put(change.fieldName, change);
    }
    Assert.areEqual(
      '2027-01-15T09:30:00.000Z',
      byField.get('Due_At__c').newValue
    );
    Assert.isNull(byField.get('Due_At__c').oldValue);
    Assert.areEqual(32768, byField.get('Description__c').newValue.length());
  }

  @IsTest
  static void membersAndProjectsAreTracked() {
    Id memberId = fakeId(Workspace_Member__c.SObjectType);
    Workspace_Member__c oldRecord = new Workspace_Member__c(
      Id = memberId,
      Workspace__c = WORKSPACE_ID,
      Role__c = 'Viewer',
      Status__c = 'Active'
    );
    Workspace_Member__c newRecord = oldRecord.clone(true);
    newRecord.Role__c = 'Admin';
    List<ActivityTracker.Change> changes = diff(oldRecord, newRecord);
    Assert.areEqual(new List<String>{ 'Updated:Role__c' }, actions(changes));
    Assert.areEqual('Workspace_Member', changes[0].objectType);
    Assert.areEqual(WORKSPACE_ID, changes[0].workspaceId);

    Project__c project = new Project__c(
      Id = PROJECT_ID,
      Workspace__c = WORKSPACE_ID,
      Name = 'Web',
      Is_Archived__c = false
    );
    Project__c archived = project.clone(true);
    archived.Is_Archived__c = true;
    changes = diff(project, archived);
    Assert.areEqual(
      new List<String>{ 'Archived:Is_Archived__c' },
      actions(changes)
    );
    Assert.areEqual(PROJECT_ID, changes[0].projectId);
  }

  @IsTest
  static void workflowChangesLogTheVersionsAndFindTheWorkspace() {
    Project__c project = PmimpTestData.createTeamProject('Act', 'ACT');
    Workflow__c oldRecord = [
      SELECT Id, Project__c, Version__c
      FROM Workflow__c
      WHERE Project__c = :project.Id
      WITH SYSTEM_MODE
    ];
    Workflow__c newRecord = oldRecord.clone(true);
    newRecord.Version__c = 2;
    List<ActivityTracker.Change> changes = diff(oldRecord, newRecord);
    Assert.areEqual(new List<String>{ 'Updated:Version__c' }, actions(changes));
    Assert.areEqual('1', changes[0].oldValue);
    Assert.areEqual('2', changes[0].newValue);
    Assert.areEqual(
      [
        SELECT Workspace__c
        FROM Project__c
        WHERE Id = :project.Id
        WITH SYSTEM_MODE
      ]
      .Workspace__c,
      changes[0].workspaceId
    );
  }

  @IsTest
  static void untrackedObjectsAndEmptyInputGiveNothing() {
    Assert.isTrue(
      ActivityTracker.instance.track(
          new List<SObject>{ new Log__c(Id = fakeId(Log__c.SObjectType)) },
          null
        )
        .isEmpty()
    );
    Assert.isTrue(
      ActivityTracker.instance.track(new List<SObject>(), null).isEmpty()
    );
    Assert.isTrue(ActivityTracker.instance.track(null, null).isEmpty());
  }
}
