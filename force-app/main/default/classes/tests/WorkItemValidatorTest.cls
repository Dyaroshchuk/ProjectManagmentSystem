/**
 * Every WorkItemValidator rule with a passing and a failing case. Project VAL and OTH use
 * the Simple workflow: TODO -> IN_PROGRESS -> DONE (DONE -> IN_PROGRESS, IN_PROGRESS -> TODO).
 */
// One small test per rule (positive and negative); the class total is their sum.
@SuppressWarnings('PMD.CyclomaticComplexity')
@IsTest
private class WorkItemValidatorTest {
  private static final Map<String, Id> PROJECT_IDS = new Map<String, Id>();

  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('ValOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('ValMember', PmimpTestData.USER);
    User leaver = PmimpTestData.createUser('ValLeaver', PmimpTestData.USER);
    PmimpTestData.createUser('ValOutsider', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Validation');
    List<Workspace_Member__c> added;
    System.runAs(owner) {
      added = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member'),
          new MembershipService.NewMember(ws.Id, leaver.Id, 'Member')
        }
      );
      MembershipService.instance.removeMembers(new Set<Id>{ added[1].Id });
    }
    // Every membership, the Owner's too, so access comes from the groups (not ownership).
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
    PmimpTestData.createProject(owner, ws.Id, 'VAL');
    PmimpTestData.createProject(owner, ws.Id, 'OTH');
  }

  // ---- helpers ------------------------------------------------------------------

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId(String prefix) {
    if (!PROJECT_IDS.containsKey(prefix)) {
      PROJECT_IDS.put(
        prefix,
        [
          SELECT Id
          FROM Project__c
          WHERE Key_Prefix__c = :prefix
          WITH SYSTEM_MODE
        ]
        .Id
      );
    }
    return PROJECT_IDS.get(prefix);
  }

  private static Work_Item__c newItem(String status) {
    return new Work_Item__c(
      Title__c = 'Item',
      Project__c = projectId('VAL'),
      Status_Key__c = status
    );
  }

  private static Work_Item__c insertItem(Work_Item__c item) {
    System.runAs(user('ValOwner')) {
      insert item;
    }
    return item;
  }

  private static Work_Item__c subtaskOf(Work_Item__c parent, String status) {
    Work_Item__c subtask = newItem(status);
    subtask.Parent__c = parent.Id;
    return insertItem(subtask);
  }

  private static void updateAsOwner(List<Work_Item__c> items) {
    System.runAs(user('ValOwner')) {
      update items;
    }
  }

  private static void updateAsOwner(Work_Item__c item) {
    updateAsOwner(new List<Work_Item__c>{ item });
  }

  // Runs the save and returns the first error message, or null (for expected successes:
  // a failure then shows the message).
  private static String errorOf(Work_Item__c item, Boolean isInsert) {
    try {
      if (isInsert) {
        insertItem(item);
      } else {
        updateAsOwner(item);
      }
      return null;
    } catch (DmlException e) {
      return e.getDmlMessage(0);
    }
  }

  // Runs the save and returns the error code of the first error, or null.
  private static String codeOf(Work_Item__c item, Boolean isInsert) {
    try {
      if (isInsert) {
        insertItem(item);
      } else {
        updateAsOwner(item);
      }
      return null;
    } catch (DmlException e) {
      return ErrorDto.fromDmlException(e)[0].code;
    }
  }

  private static Work_Item__c saved(Id itemId) {
    return [
      SELECT Name, Status_Key__c, Status_Category__c, Is_Subtask__c, Title__c
      FROM Work_Item__c
      WHERE Id = :itemId
      WITH SYSTEM_MODE
    ];
  }

  private static void archiveProject(String prefix, Boolean archived) {
    Database.update(
      new Project__c(Id = projectId(prefix), Is_Archived__c = archived),
      System.AccessLevel.SYSTEM_MODE
    );
  }

  // ---- project and status -----------------------------------------------------------

  @IsTest
  static void anItemNeedsAProject() {
    Work_Item__c item = newItem('TODO');
    item.Project__c = null;
    Assert.areEqual(ErrorCodes.VALIDATION, codeOf(item, true));
    Assert.isNull(errorOf(newItem('TODO'), true));
  }

  @IsTest
  static void aNewItemStartsInTheDefaultStatus() {
    Work_Item__c item = insertItem(newItem(null));
    Assert.areEqual('TODO', saved(item.Id).Status_Key__c);
    Assert.areEqual('NOT_STARTED', saved(item.Id).Status_Category__c);
  }

  @IsTest
  static void theStatusMustBeInTheWorkflow() {
    Assert.areEqual(ErrorCodes.VALIDATION, codeOf(newItem('NOPE'), true));
    Work_Item__c item = insertItem(newItem('IN_PROGRESS'));
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(new Work_Item__c(Id = item.Id, Status_Key__c = 'NOPE'), false)
    );
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(new Work_Item__c(Id = item.Id, Status_Key__c = 'done'), false),
      'keys are case-sensitive'
    );
  }

  @IsTest
  static void theWorkflowDecidesWhichMovesAreAllowed() {
    Work_Item__c item = insertItem(newItem('TODO'));
    Assert.areEqual(
      ErrorCodes.INVALID_TRANSITION,
      codeOf(new Work_Item__c(Id = item.Id, Status_Key__c = 'DONE'), false),
      'TODO -> DONE skips IN_PROGRESS'
    );
    Assert.isNull(
      errorOf(
        new Work_Item__c(Id = item.Id, Status_Key__c = 'IN_PROGRESS'),
        false
      )
    );
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Title__c = 'Same status'), false)
    );
  }

  @IsTest
  static void aSystemMoveSkipsTheTransitionCheck() {
    Work_Item__c item = insertItem(newItem('TODO'));
    WorkItemValidator.systemMove = true;
    String code = codeOf(
      new Work_Item__c(Id = item.Id, Status_Key__c = 'DONE'),
      false
    );
    WorkItemValidator.systemMove = false;
    Assert.isNull(code);
    Assert.areEqual('DONE', saved(item.Id).Status_Category__c);
  }

  // ---- immutable fields -------------------------------------------------------------

  @IsTest
  static void projectAndKeyNeverChange() {
    Work_Item__c item = insertItem(newItem('TODO'));
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(
        new Work_Item__c(Id = item.Id, Project__c = projectId('OTH')),
        false
      )
    );
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(new Work_Item__c(Id = item.Id, Name = 'VAL-999'), false)
    );
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Title__c = 'Renamed'), false)
    );
    Assert.areEqual('VAL-1', saved(item.Id).Name);
  }

  @IsTest
  static void theWorkspaceNeverChanges() {
    Work_Item__c item = insertItem(newItem('TODO'));
    Id otherWorkspace = PmimpTestData.createWorkspace(
        user('ValOwner'),
        'Elsewhere'
      )
      .Id;
    // System mode: users can't edit Workspace__c at all (read-only field).
    Database.SaveResult result = Database.update(
      new Work_Item__c(Id = item.Id, Workspace__c = otherWorkspace),
      false,
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.isFalse(result.isSuccess());
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      ErrorDto.fromDatabaseError(result.getErrors()[0]).code
    );
  }

  // ---- parent and subtasks ----------------------------------------------------------

  @IsTest
  static void aSubtaskSitsUnderAParentInTheSameProject() {
    Work_Item__c parent = insertItem(newItem('TODO'));
    Work_Item__c subtask = subtaskOf(parent, 'TODO');
    Assert.isTrue(saved(subtask.Id).Is_Subtask__c);

    Work_Item__c elsewhere = newItem('TODO');
    elsewhere.Project__c = projectId('OTH');
    elsewhere.Parent__c = parent.Id;
    Assert.areEqual(ErrorCodes.INVALID_PARENT, codeOf(elsewhere, true));
  }

  @IsTest
  static void subtasksAreOneLevelDeep() {
    Work_Item__c parent = insertItem(newItem('TODO'));
    Work_Item__c subtask = subtaskOf(parent, 'TODO');
    Work_Item__c grandchild = newItem('TODO');
    grandchild.Parent__c = subtask.Id;
    Assert.areEqual(ErrorCodes.INVALID_PARENT, codeOf(grandchild, true));

    Work_Item__c other = insertItem(newItem('TODO'));
    Assert.areEqual(
      ErrorCodes.INVALID_PARENT,
      codeOf(new Work_Item__c(Id = parent.Id, Parent__c = other.Id), false),
      'an item with subtasks cannot become a subtask'
    );
    Assert.isNull(
      errorOf(new Work_Item__c(Id = other.Id, Parent__c = parent.Id), false),
      'an item without subtasks can'
    );
  }

  @IsTest
  static void anItemIsNotItsOwnParent() {
    Work_Item__c item = insertItem(newItem('TODO'));
    // The platform rejects it before the trigger (CIRCULAR_DEPENDENCY -> VALIDATION).
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(new Work_Item__c(Id = item.Id, Parent__c = item.Id), false)
    );
  }

  @IsTest
  static void aMissingParentIsRejected() {
    Work_Item__c gone = insertItem(newItem('TODO'));
    // Items are never deleted except with the bypass (what an admin's bypass does).
    BypassService.bypass('WorkItemTriggerHandler');
    Database.delete(gone, System.AccessLevel.SYSTEM_MODE);
    BypassService.clearBypass('WorkItemTriggerHandler');
    Work_Item__c orphan = newItem('TODO');
    orphan.Parent__c = gone.Id;
    Assert.areEqual(ErrorCodes.INVALID_PARENT, codeOf(orphan, true));
  }

  @IsTest
  static void noNewSubtasksUnderAnArchivedParent() {
    Work_Item__c parent = insertItem(newItem('TODO'));
    updateAsOwner(new Work_Item__c(Id = parent.Id, Is_Archived__c = true));
    Work_Item__c subtask = newItem('TODO');
    subtask.Parent__c = parent.Id;
    Assert.areEqual(ErrorCodes.PARENT_ARCHIVED, codeOf(subtask, true));
  }

  // ---- assignee ---------------------------------------------------------------------

  @IsTest
  static void theAssigneeIsAnActiveMember() {
    Work_Item__c item = newItem('TODO');
    item.Assignee__c = user('ValMember').Id;
    Assert.isNull(errorOf(item, true));
    for (String lastName : new List<String>{ 'ValOutsider', 'ValLeaver' }) {
      Assert.areEqual(
        ErrorCodes.VALIDATION,
        codeOf(
          new Work_Item__c(Id = item.Id, Assignee__c = user(lastName).Id),
          false
        ),
        lastName
      );
    }
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Assignee__c = null), false),
      'unassigning is fine'
    );
  }

  // ---- open subtasks ----------------------------------------------------------------

  @IsTest
  static void aParentWaitsForItsOpenSubtasks() {
    Work_Item__c parent = insertItem(newItem('IN_PROGRESS'));
    Work_Item__c subtask = subtaskOf(parent, 'IN_PROGRESS');
    Assert.areEqual(
      ErrorCodes.OPEN_SUBTASKS,
      codeOf(new Work_Item__c(Id = parent.Id, Status_Key__c = 'DONE'), false)
    );
    updateAsOwner(new Work_Item__c(Id = subtask.Id, Status_Key__c = 'DONE'));
    Assert.isNull(
      errorOf(new Work_Item__c(Id = parent.Id, Status_Key__c = 'DONE'), false)
    );
  }

  @IsTest
  static void archivedSubtasksDoNotHoldTheParentBack() {
    Work_Item__c parent = insertItem(newItem('IN_PROGRESS'));
    Work_Item__c subtask = subtaskOf(parent, 'TODO');
    updateAsOwner(new Work_Item__c(Id = subtask.Id, Is_Archived__c = true));
    Assert.isNull(
      errorOf(new Work_Item__c(Id = parent.Id, Status_Key__c = 'DONE'), false)
    );
  }

  @IsTest
  static void parentAndSubtasksCanFinishInOneSave() {
    Work_Item__c parent = insertItem(newItem('IN_PROGRESS'));
    Work_Item__c subtask = subtaskOf(parent, 'IN_PROGRESS');
    updateAsOwner(
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Status_Key__c = 'DONE'),
        new Work_Item__c(Id = subtask.Id, Status_Key__c = 'DONE')
      }
    );
    Assert.areEqual('DONE', saved(parent.Id).Status_Category__c);
  }

  // ---- archived items -----------------------------------------------------------------

  @IsTest
  static void anArchivedItemIsReadOnlyUntilRestored() {
    Work_Item__c item = insertItem(newItem('TODO'));
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Is_Archived__c = true), false),
      'archiving is allowed'
    );
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf(new Work_Item__c(Id = item.Id, Title__c = 'Edited'), false)
    );
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Is_Archived__c = false), false),
      'restoring is allowed'
    );
    Assert.isNull(
      errorOf(new Work_Item__c(Id = item.Id, Title__c = 'Edited'), false)
    );
  }

  @IsTest
  static void aSystemMoveMayRemapAnArchivedItem() {
    Work_Item__c item = insertItem(newItem('TODO'));
    updateAsOwner(new Work_Item__c(Id = item.Id, Is_Archived__c = true));
    WorkItemValidator.systemMove = true;
    String code = codeOf(
      new Work_Item__c(Id = item.Id, Status_Key__c = 'IN_PROGRESS'),
      false
    );
    WorkItemValidator.systemMove = false;
    Assert.isNull(code);
  }

  @IsTest
  static void aSubtaskIsRestoredOnlyWithItsParent() {
    Work_Item__c parent = insertItem(newItem('TODO'));
    Work_Item__c subtask = subtaskOf(parent, 'TODO');
    updateAsOwner(
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = true),
        new Work_Item__c(Id = subtask.Id, Is_Archived__c = true)
      }
    );
    Assert.areEqual(
      ErrorCodes.PARENT_ARCHIVED,
      codeOf(new Work_Item__c(Id = subtask.Id, Is_Archived__c = false), false)
    );
    updateAsOwner(
      new List<Work_Item__c>{
        new Work_Item__c(Id = parent.Id, Is_Archived__c = false),
        new Work_Item__c(Id = subtask.Id, Is_Archived__c = false)
      }
    );
    Assert.isFalse(
      [
        SELECT Is_Archived__c
        FROM Work_Item__c
        WHERE Id = :subtask.Id
        WITH SYSTEM_MODE
      ]
      .Is_Archived__c,
      'restored together'
    );
  }

  // ---- archived project or workspace ----------------------------------------------------

  @IsTest
  static void anArchivedProjectMakesItsItemsReadOnly() {
    Work_Item__c item = insertItem(newItem('TODO'));
    Work_Item__c transferred = insertItem(newItem('TODO'));
    archiveProject('VAL', true);
    Assert.areEqual(
      ErrorCodes.READ_ONLY_CONTAINER,
      codeOf(newItem('TODO'), true)
    );
    Assert.areEqual(
      ErrorCodes.READ_ONLY_CONTAINER,
      codeOf(new Work_Item__c(Id = item.Id, Title__c = 'Edited'), false)
    );
    // OwnershipService reassigns items in system mode; that must keep working.
    Database.SaveResult transfer = Database.update(
      new Work_Item__c(Id = transferred.Id, OwnerId = user('ValMember').Id),
      false,
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.isTrue(transfer.isSuccess(), 'ownership transfers still run');
    archiveProject('VAL', false);
    Assert.areEqual(
      null,
      errorOf(new Work_Item__c(Id = item.Id, Title__c = 'Edited'), false),
      'restoring the project lifts it'
    );
  }

  @IsTest
  static void anArchivedWorkspaceMakesItsItemsReadOnly() {
    Id workspaceId = [
      SELECT Workspace__c
      FROM Project__c
      WHERE Key_Prefix__c = 'VAL'
      WITH SYSTEM_MODE
    ]
    .Workspace__c;
    Database.update(
      new Workspace__c(Id = workspaceId, Is_Archived__c = true),
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.areEqual(
      ErrorCodes.READ_ONLY_CONTAINER,
      codeOf(newItem('TODO'), true)
    );
  }

  // ---- bulk -------------------------------------------------------------------------

  @IsTest
  static void twoHundredItemsAreValidatedTogether() {
    Work_Item__c parent = insertItem(newItem('IN_PROGRESS'));
    Id assigneeId = user('ValMember').Id;
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < 200; i++) {
      Work_Item__c item = newItem(Math.mod(i, 2) == 0 ? 'TODO' : 'IN_PROGRESS');
      item.Parent__c = Math.mod(i, 4) == 0 ? parent.Id : null;
      item.Assignee__c = assigneeId;
      items.add(item);
    }
    Test.startTest();
    System.runAs(user('ValOwner')) {
      insert items;
      for (Work_Item__c item : items) {
        item.Status_Key__c = item.Status_Key__c == 'TODO'
          ? 'IN_PROGRESS'
          : 'DONE';
      }
      update items;
    }
    Test.stopTest();
    Assert.areEqual(
      100,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Status_Category__c = 'DONE' AND Project__r.Key_Prefix__c = 'VAL'
        WITH SYSTEM_MODE
      ]
    );
  }
}
