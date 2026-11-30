/**
 * Work Item trigger behaviour from task 2.7: stamps, bottom position, no delete, archive
 * cascade and parent reopen. Project TRG uses the Simple workflow
 * (TODO -> IN_PROGRESS -> DONE, DONE -> IN_PROGRESS).
 */
// One small test per behaviour; the class total is their sum.
@SuppressWarnings('PMD.CyclomaticComplexity')
@IsTest
private class WorkItemTriggerTest {
  private static final Datetime LONG_AGO = Datetime.newInstanceGmt(2020, 1, 1);
  private static Id cachedProjectId;

  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('TrgOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('TrgMember', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Trigger');
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member')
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
    PmimpTestData.createProject(owner, ws.Id, 'TRG');
  }

  // ---- helpers ------------------------------------------------------------------

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId() {
    if (cachedProjectId == null) {
      cachedProjectId = [
        SELECT Id
        FROM Project__c
        WHERE Key_Prefix__c = 'TRG'
        WITH SYSTEM_MODE
      ]
      .Id;
    }
    return cachedProjectId;
  }

  private static Work_Item__c newItem(String status, Id parentId) {
    return new Work_Item__c(
      Title__c = 'Item',
      Project__c = projectId(),
      Status_Key__c = status,
      Parent__c = parentId
    );
  }

  private static Work_Item__c insertAs(String lastName, Work_Item__c item) {
    System.runAs(user(lastName)) {
      insert item;
    }
    return item;
  }

  private static void updateAs(String lastName, List<Work_Item__c> items) {
    System.runAs(user(lastName)) {
      update items;
    }
  }

  private static void move(Id itemId, String status) {
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = itemId, Status_Key__c = status)
      }
    );
  }

  private static String errorCode(Database.SaveResult result) {
    return result.isSuccess()
      ? null
      : ErrorDto.fromDatabaseError(result.getErrors()[0]).code;
  }

  private static Database.SaveResult tryUpdate(Work_Item__c change) {
    Database.SaveResult result;
    System.runAs(user('TrgOwner')) {
      result = Database.update(change, false);
    }
    return result;
  }

  private static Database.SaveResult tryInsert(Work_Item__c item) {
    Database.SaveResult result;
    System.runAs(user('TrgOwner')) {
      result = Database.insert(item, false);
    }
    return result;
  }

  // Writes stamps directly (they are protected by the trigger).
  private static void forceFields(Work_Item__c change) {
    BypassService.bypass('WorkItemTriggerHandler');
    Database.update(change, System.AccessLevel.SYSTEM_MODE);
    BypassService.clearBypass('WorkItemTriggerHandler');
  }

  private static Work_Item__c saved(Id itemId) {
    return [
      SELECT
        Status_Key__c,
        Status_Category__c,
        Reporter__c,
        Status_Changed_At__c,
        Completed_At__c,
        Is_Archived__c,
        Archived_At__c,
        Archived_By__c,
        Position__c
      FROM Work_Item__c
      WHERE Id = :itemId
      WITH SYSTEM_MODE
    ];
  }

  // ---- stamps -------------------------------------------------------------------------

  @IsTest
  static void theCreatorIsTheReporterForGood() {
    Work_Item__c item = insertAs('TrgMember', newItem('TODO', null));
    Assert.areEqual(user('TrgMember').Id, saved(item.Id).Reporter__c);
    Database.update(
      new Work_Item__c(Id = item.Id, Reporter__c = user('TrgOwner').Id),
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.areEqual(user('TrgMember').Id, saved(item.Id).Reporter__c, 'kept');
  }

  @IsTest
  static void statusChangedAtFollowsTheStatusOnly() {
    Work_Item__c item = insertAs('TrgOwner', newItem('TODO', null));
    Assert.isNotNull(saved(item.Id).Status_Changed_At__c);
    forceFields(
      new Work_Item__c(Id = item.Id, Status_Changed_At__c = LONG_AGO)
    );
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{ new Work_Item__c(Id = item.Id, Title__c = 'New') }
    );
    Assert.areEqual(
      LONG_AGO,
      saved(item.Id).Status_Changed_At__c,
      'title only'
    );
    move(item.Id, 'IN_PROGRESS');
    Assert.isTrue(saved(item.Id).Status_Changed_At__c > LONG_AGO);
  }

  @IsTest
  static void completedAtIsSetInDoneAndClearedOutside() {
    Work_Item__c born = insertAs('TrgOwner', newItem('DONE', null));
    Assert.isNotNull(saved(born.Id).Completed_At__c, 'created done');

    Work_Item__c item = insertAs('TrgOwner', newItem('IN_PROGRESS', null));
    Assert.isNull(saved(item.Id).Completed_At__c);
    move(item.Id, 'DONE');
    Assert.isNotNull(saved(item.Id).Completed_At__c);
    forceFields(new Work_Item__c(Id = item.Id, Completed_At__c = LONG_AGO));
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = item.Id, Title__c = 'Still done')
      }
    );
    Assert.areEqual(
      LONG_AGO,
      saved(item.Id).Completed_At__c,
      'kept while done'
    );
    move(item.Id, 'IN_PROGRESS');
    Assert.isNull(saved(item.Id).Completed_At__c);
  }

  @IsTest
  static void archivingStampsWhoAndWhen() {
    Work_Item__c item = insertAs('TrgOwner', newItem('TODO', null));
    updateAs(
      'TrgMember',
      new List<Work_Item__c>{
        new Work_Item__c(Id = item.Id, Is_Archived__c = true)
      }
    );
    Work_Item__c archived = saved(item.Id);
    Assert.areEqual(user('TrgMember').Id, archived.Archived_By__c);
    Assert.isNotNull(archived.Archived_At__c);
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = item.Id, Is_Archived__c = false)
      }
    );
    Assert.isNull(saved(item.Id).Archived_At__c);
    Assert.isNull(saved(item.Id).Archived_By__c);
  }

  // ---- position -----------------------------------------------------------------------

  @IsTest
  static void newItemsGoToTheBottomOfTheirColumn() {
    List<Work_Item__c> items = new List<Work_Item__c>{
      newItem('TODO', null),
      newItem('TODO', null),
      newItem('IN_PROGRESS', null)
    };
    System.runAs(user('TrgOwner')) {
      insert items;
    }
    Work_Item__c third = insertAs('TrgOwner', newItem('TODO', null));
    Work_Item__c placed = newItem('TODO', null);
    placed.Position__c = 0.5;
    insertAs('TrgOwner', placed);

    Assert.areEqual(1, saved(items[0].Id).Position__c);
    Assert.areEqual(2, saved(items[1].Id).Position__c);
    Assert.areEqual(1, saved(items[2].Id).Position__c, 'own column');
    Assert.areEqual(3, saved(third.Id).Position__c);
    Assert.areEqual(
      0.5,
      saved(placed.Id).Position__c,
      'given positions are kept'
    );
  }

  @IsTest
  static void aStatusChangeWithoutAPositionGoesToTheBottom() {
    insertAs('TrgOwner', newItem('IN_PROGRESS', null)); // position 1 there
    Work_Item__c moved = insertAs('TrgOwner', newItem('TODO', null));
    move(moved.Id, 'IN_PROGRESS');
    Assert.areEqual(2, saved(moved.Id).Position__c);

    Work_Item__c dropped = insertAs('TrgOwner', newItem('TODO', null));
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(
          Id = dropped.Id,
          Status_Key__c = 'IN_PROGRESS',
          Position__c = 1.5
        )
      }
    );
    Assert.areEqual(
      1.5,
      saved(dropped.Id).Position__c,
      'drag and drop position kept'
    );
  }

  // ---- delete -------------------------------------------------------------------------

  @IsTest
  static void itemsAreArchivedNotDeleted() {
    Work_Item__c item = insertAs('TrgOwner', newItem('TODO', null));
    Database.DeleteResult refused = Database.delete(
      item.Id,
      false,
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(refused.isSuccess());
    Assert.areEqual(
      ErrorCodes.FORBIDDEN,
      ErrorDto.fromDatabaseError(refused.getErrors()[0]).code
    );
    BypassService.bypass('WorkItemTriggerHandler');
    Assert.isTrue(
      Database.delete(item.Id, false, System.AccessLevel.SYSTEM_MODE)
        .isSuccess()
    );
  }

  // ---- archive cascade ------------------------------------------------------------------

  @IsTest
  static void archivingAParentArchivesItsSubtasksAndRestoringBringsThemBack() {
    Work_Item__c parent = insertAs('TrgOwner', newItem('TODO', null));
    Work_Item__c first = insertAs('TrgOwner', newItem('TODO', parent.Id));
    Work_Item__c second = insertAs('TrgMember', newItem('TODO', parent.Id));
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = true)
      }
    );
    Assert.isTrue(saved(first.Id).Is_Archived__c);
    Assert.isTrue(saved(second.Id).Is_Archived__c, 'whoever owns it');

    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = false)
      }
    );
    Assert.isFalse(saved(first.Id).Is_Archived__c);
    Assert.isFalse(saved(second.Id).Is_Archived__c);
  }

  @IsTest
  static void aSubtaskArchivedEarlierStaysArchived() {
    Work_Item__c parent = insertAs('TrgOwner', newItem('TODO', null));
    Work_Item__c earlier = insertAs('TrgOwner', newItem('TODO', parent.Id));
    Work_Item__c withParent = insertAs('TrgOwner', newItem('TODO', parent.Id));
    forceFields(
      new Work_Item__c(
        Id = earlier.Id,
        Is_Archived__c = true,
        Archived_At__c = LONG_AGO
      )
    );
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = true)
      }
    );
    updateAs(
      'TrgOwner',
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = false)
      }
    );
    Assert.isTrue(
      saved(earlier.Id).Is_Archived__c,
      'archived on its own before'
    );
    Assert.isFalse(saved(withParent.Id).Is_Archived__c);
  }

  @IsTest
  static void twoHundredSubtasksFollowTheirParents() {
    List<Work_Item__c> parents = new List<Work_Item__c>{
      newItem('TODO', null),
      newItem('TODO', null)
    };
    System.runAs(user('TrgOwner')) {
      insert parents;
    }
    List<Work_Item__c> subtasks = new List<Work_Item__c>();
    for (Integer i = 0; i < 200; i++) {
      subtasks.add(newItem('TODO', parents[Math.mod(i, 2)].Id));
    }
    Test.startTest();
    System.runAs(user('TrgOwner')) {
      insert subtasks;
      update new List<Work_Item__c>{
        new Work_Item__c(Id = parents[0].Id, Is_Archived__c = true),
        new Work_Item__c(Id = parents[1].Id, Is_Archived__c = true)
      };
    }
    Test.stopTest();
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Parent__c IN :parents AND Is_Archived__c = TRUE
        WITH SYSTEM_MODE
      ]
    );
  }

  // ---- parent reopen ----------------------------------------------------------------------

  @IsTest
  static void reopeningASubtaskNeedsConfirmationAndReopensTheParent() {
    Work_Item__c parent = insertAs('TrgOwner', newItem('IN_PROGRESS', null));
    Work_Item__c subtask = insertAs(
      'TrgOwner',
      newItem('IN_PROGRESS', parent.Id)
    );
    move(subtask.Id, 'DONE');
    move(parent.Id, 'DONE');

    Database.SaveResult unconfirmed = tryUpdate(
      new Work_Item__c(Id = subtask.Id, Status_Key__c = 'IN_PROGRESS')
    );
    Assert.areEqual(ErrorCodes.CONFIRMATION_REQUIRED, errorCode(unconfirmed));
    Assert.areEqual('DONE', saved(parent.Id).Status_Key__c, 'nothing changed');

    ParentReopen.confirmed = true;
    Assert.isNull(
      errorCode(
        tryUpdate(
          new Work_Item__c(Id = subtask.Id, Status_Key__c = 'IN_PROGRESS')
        )
      )
    );
    ParentReopen.confirmed = false;
    Assert.areEqual(
      'IN_PROGRESS',
      saved(parent.Id).Status_Key__c,
      'first IN_PROGRESS status'
    );
    Assert.isNull(saved(parent.Id).Completed_At__c);
  }

  @IsTest
  static void anOpenSubtaskAddedToADoneParentReopensIt() {
    Work_Item__c parent = insertAs('TrgOwner', newItem('DONE', null));
    Assert.isNull(
      errorCode(tryInsert(newItem('DONE', parent.Id))),
      'a done subtask is fine'
    );
    Assert.areEqual(
      ErrorCodes.CONFIRMATION_REQUIRED,
      errorCode(tryInsert(newItem('TODO', parent.Id)))
    );
    ParentReopen.confirmed = true;
    Assert.isNull(errorCode(tryInsert(newItem('TODO', parent.Id))));
    ParentReopen.confirmed = false;
    Assert.areEqual('IN_PROGRESS', saved(parent.Id).Status_Key__c);
  }

  @IsTest
  static void aStatusRemapNeverReopensAParent() {
    Work_Item__c parent = insertAs('TrgOwner', newItem('IN_PROGRESS', null));
    Work_Item__c subtask = insertAs(
      'TrgOwner',
      newItem('IN_PROGRESS', parent.Id)
    );
    move(subtask.Id, 'DONE');
    move(parent.Id, 'DONE');
    WorkItemValidator.systemMove = true;
    Database.SaveResult result = tryUpdate(
      new Work_Item__c(Id = subtask.Id, Status_Key__c = 'TODO')
    );
    WorkItemValidator.systemMove = false;
    Assert.isNull(errorCode(result));
    Assert.areEqual('DONE', saved(parent.Id).Status_Key__c);
  }
}
