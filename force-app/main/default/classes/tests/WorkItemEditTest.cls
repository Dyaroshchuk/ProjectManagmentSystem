/**
 * Item modal use cases: WorkItemController -> WorkItemEditService (detail, create, edit,
 * archive with preview, assignees). Project EDT uses the Simple workflow.
 */
// One small test per behaviour; the class total is their sum.
@SuppressWarnings('PMD.CyclomaticComplexity')
@IsTest
private class WorkItemEditTest {
  @TestSetup
  static void setup() {
    Project__c project = PmimpTestData.createTeamProject('Edt', 'EDT');
    User owner = [
      SELECT Id
      FROM User
      WHERE LastName = 'EdtOwner'
      WITH SYSTEM_MODE
    ];
    PmimpTestData.createItems(
      owner,
      project,
      new List<String>{ 'IN_PROGRESS' }
    );
  }

  // ---- helpers ------------------------------------------------------------------

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId() {
    return [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'EDT'
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  private static Work_Item__c parent() {
    return [
      SELECT Id, LastModifiedDate
      FROM Work_Item__c
      WHERE Name = 'EDT-1'
      WITH SYSTEM_MODE
    ];
  }

  private static ItemInput newInput(String title) {
    ItemInput input = new ItemInput();
    input.projectId = projectId();
    input.title = title;
    return input;
  }

  // Error code of a failing call, or null.
  private static String codeOf(
    String lastName,
    ItemInput input,
    Boolean isCreate
  ) {
    try {
      System.runAs(user(lastName)) {
        if (isCreate) {
          WorkItemController.createItem(input);
        } else {
          WorkItemController.updateItem(input);
        }
      }
      return null;
    } catch (AuraHandledException e) {
      return (String) ((Map<String, Object>) JSON.deserializeUntyped(
          e.getMessage()
        ))
        .get('code');
    }
  }

  private static Work_Item__c saved(Id itemId) {
    return [
      SELECT
        Title__c,
        Description__c,
        Status_Key__c,
        Priority__c,
        Assignee__c,
        Due_At__c,
        Parent__c,
        Is_Archived__c
      FROM Work_Item__c
      WHERE Id = :itemId
      WITH SYSTEM_MODE
    ];
  }

  // ---- create -------------------------------------------------------------------------

  @IsTest
  static void aMemberCreatesAnItemWithItsFields() {
    ItemInput input = newInput('Write docs');
    input.description = 'All of them';
    input.priority = 'High';
    input.assigneeId = user('EdtMember').Id;
    input.dueAt = Datetime.newInstanceGmt(2027, 1, 15, 9, 0, 0);
    WorkItemDto created;
    System.runAs(user('EdtMember')) {
      created = WorkItemController.createItem(input);
    }
    Assert.areEqual('EDT-2', created.key);
    Assert.areEqual('TODO', created.statusKey, 'default status');
    Work_Item__c row = saved(created.id);
    Assert.areEqual('All of them', row.Description__c);
    Assert.areEqual('High', row.Priority__c);
    Assert.areEqual(input.dueAt, row.Due_At__c);
  }

  @IsTest
  static void aSubtaskTakesItsParentsProject() {
    ItemInput input = new ItemInput();
    input.parentId = parent().Id;
    input.title = 'Step one';
    WorkItemDto created;
    System.runAs(user('EdtMember')) {
      created = WorkItemController.createItem(input);
    }
    Assert.isTrue(created.isSubtask);
    Assert.areEqual(projectId(), created.projectId);
    Assert.areEqual('EDT-1', created.parentKey);
  }

  @IsTest
  static void createNeedsATitleAndAPlace() {
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf('EdtMember', newInput(' '), true)
    );
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      codeOf('EdtMember', new ItemInput(), true)
    );
    Assert.areEqual(ErrorCodes.VALIDATION, codeOf('EdtMember', null, true));
  }

  @IsTest
  static void viewersAndOutsidersCannotCreate() {
    Assert.areEqual(
      ErrorCodes.FORBIDDEN,
      codeOf('EdtViewer', newInput('No'), true)
    );
    Assert.areEqual(
      ErrorCodes.NOT_FOUND,
      codeOf('EdtOutsider', newInput('No'), true)
    );
  }

  @IsTest
  static void addingAnOpenSubtaskToADoneParentNeedsConfirmation() {
    System.runAs(user('EdtOwner')) {
      update new Work_Item__c(Id = parent().Id, Status_Key__c = 'DONE');
    }
    ItemInput input = new ItemInput();
    input.parentId = parent().Id;
    input.title = 'Late step';
    Assert.areEqual(
      ErrorCodes.CONFIRMATION_REQUIRED,
      codeOf('EdtMember', input, true)
    );
    input.confirmParentReopen = true;
    Assert.isNull(codeOf('EdtMember', input, true));
    Assert.areEqual(
      'IN_PROGRESS',
      saved(parent().Id).Status_Key__c,
      'reopened'
    );
  }

  // ---- edit -----------------------------------------------------------------------------

  @IsTest
  static void editingChangesTheFields() {
    ItemInput input = new ItemInput();
    input.id = parent().Id;
    input.lastModifiedAt = parent().LastModifiedDate;
    input.title = 'Renamed';
    input.statusKey = 'DONE';
    input.priority = 'Low';
    Assert.isNull(codeOf('EdtMember', input, false));
    Work_Item__c row = saved(parent().Id);
    Assert.areEqual('Renamed', row.Title__c);
    Assert.areEqual('DONE', row.Status_Key__c);
    Assert.areEqual('Low', row.Priority__c);
  }

  @IsTest
  static void editingFollowsTheRulesAndTheVersion() {
    ItemInput input = new ItemInput();
    input.id = parent().Id;
    input.title = 'Back';
    input.statusKey = 'NOPE';
    Assert.areEqual(ErrorCodes.VALIDATION, codeOf('EdtMember', input, false));

    input.statusKey = null;
    input.lastModifiedAt = parent().LastModifiedDate.addSeconds(-60);
    Assert.areEqual(ErrorCodes.CONFLICT, codeOf('EdtMember', input, false));

    input.lastModifiedAt = null;
    Assert.areEqual(ErrorCodes.FORBIDDEN, codeOf('EdtViewer', input, false));
    input.id = null;
    Assert.areEqual(ErrorCodes.NOT_FOUND, codeOf('EdtMember', input, false));
  }

  // ---- detail, archive, assignees ---------------------------------------------------------

  @IsTest
  static void theDetailHasDescriptionSubtasksAndPermission() {
    ItemInput child = new ItemInput();
    child.parentId = parent().Id;
    child.title = 'Child';
    System.runAs(user('EdtOwner')) {
      WorkItemController.createItem(child);
      update new Work_Item__c(Id = parent().Id, Description__c = 'Details');
    }
    WorkItemDetailDto detail;
    System.runAs(user('EdtMember')) {
      detail = WorkItemController.getItem(parent().Id);
    }
    Assert.areEqual('EDT-1', detail.item.key);
    Assert.areEqual('Details', detail.description);
    Assert.areEqual(1, detail.subtasks.size());
    Assert.isTrue(detail.canEdit);
    System.runAs(user('EdtViewer')) {
      Assert.isFalse(WorkItemController.getItem(parent().Id).canEdit, 'viewer');
    }
  }

  @IsTest
  static void archivingPreviewsAndTakesTheSubtasksAlong() {
    Id parentId = parent().Id;
    System.runAs(user('EdtOwner')) {
      insert new List<Work_Item__c>{
        new Work_Item__c(
          Title__c = 'One',
          Project__c = projectId(),
          Parent__c = parentId
        ),
        new Work_Item__c(
          Title__c = 'Two',
          Project__c = projectId(),
          Parent__c = parentId
        )
      };
    }
    System.runAs(user('EdtMember')) {
      Assert.areEqual(2, WorkItemController.previewArchive(parentId));
      Assert.isFalse(saved(parentId).Is_Archived__c, 'preview changes nothing');
      Assert.areEqual(2, WorkItemController.archiveItem(parentId));
    }
    Assert.isTrue(saved(parentId).Is_Archived__c);
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE Parent__c = :parentId AND Is_Archived__c = TRUE
        WITH SYSTEM_MODE
      ]
    );
    System.runAs(user('EdtViewer')) {
      try {
        WorkItemController.previewArchive(parentId);
        Assert.fail('viewers cannot archive');
      } catch (AuraHandledException e) {
        Assert.isTrue(e.getMessage().contains(ErrorCodes.FORBIDDEN));
      }
    }
  }

  @IsTest
  static void assigneesAreTheActiveMembers() {
    Id projectId = projectId(); // before runAs: SYSTEM_MODE still applies sharing
    List<MemberDto> members;
    System.runAs(user('EdtMember')) {
      members = WorkItemController.getAssignees(projectId);
    }
    Set<Id> userIds = new Set<Id>();
    for (MemberDto member : members) {
      userIds.add(member.userId);
      Assert.isNotNull(member.name);
    }
    Assert.areEqual(
      new Set<Id>{
        user('EdtOwner').Id,
        user('EdtMember').Id,
        user('EdtViewer').Id
      },
      userIds
    );
    System.runAs(user('EdtOutsider')) {
      try {
        WorkItemController.getAssignees(projectId);
        Assert.fail('outsiders cannot see the members');
      } catch (AuraHandledException e) {
        Assert.isTrue(e.getMessage().contains(ErrorCodes.NOT_FOUND));
      }
    }
  }
}
