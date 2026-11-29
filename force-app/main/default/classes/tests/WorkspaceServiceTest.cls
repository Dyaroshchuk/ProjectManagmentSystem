@IsTest
private class WorkspaceServiceTest {
  private static List<WorkspaceService.NewWorkspace> requests(Integer count) {
    List<WorkspaceService.NewWorkspace> result = new List<WorkspaceService.NewWorkspace>();
    for (Integer i = 0; i < count; i++) {
      result.add(
        new WorkspaceService.NewWorkspace('Workspace ' + i, 'Description ' + i)
      );
    }
    return result;
  }

  @IsTest
  static void creatorCreatesWorkspaceAndBecomesOwner() {
    User creator = PmimpTestData.createUser('Creator', PmimpTestData.CREATOR);
    Workspace__c ws;
    System.runAs(creator) {
      Test.startTest();
      ws = WorkspaceService.instance.createWorkspaces(
        new List<WorkspaceService.NewWorkspace>{
          new WorkspaceService.NewWorkspace('  Alpha  ', 'First')
        }
      )[0];
      Test.stopTest(); // runs GroupSyncQueueable (CREATE_GROUPS)
    }
    PmimpTestData.runChainedGroupSync(); // APPLY_GROUPS

    Workspace__c saved = [
      SELECT
        Name,
        OwnerId,
        Description__c,
        Admins_Group_Id__c,
        Editors_Group_Id__c,
        Viewers_Group_Id__c
      FROM Workspace__c
      WHERE Id = :ws.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Alpha', saved.Name, 'name is trimmed');
    Assert.areEqual(creator.Id, saved.OwnerId);
    Assert.areEqual('First', saved.Description__c);

    Workspace_Member__c owner = [
      SELECT User__c, Role__c, Status__c, Joined_At__c, Unique_Key__c
      FROM Workspace_Member__c
      WHERE Workspace__c = :ws.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(creator.Id, owner.User__c);
    Assert.areEqual('Owner', owner.Role__c);
    Assert.areEqual('Active', owner.Status__c);
    Assert.isNotNull(owner.Joined_At__c);
    Assert.areEqual(ws.Id + ':' + creator.Id, owner.Unique_Key__c);

    // Groups stored, nested, owner in Admins
    Assert.isNotNull(saved.Admins_Group_Id__c);
    Set<String> memberships = new Set<String>();
    for (GroupMember gm : [
      SELECT GroupId, UserOrGroupId
      FROM GroupMember
      WHERE
        GroupId IN (
          :saved.Admins_Group_Id__c,
          :saved.Editors_Group_Id__c,
          :saved.Viewers_Group_Id__c
        )
      WITH SYSTEM_MODE
    ]) {
      memberships.add(gm.GroupId + '>' + gm.UserOrGroupId);
    }
    Assert.areEqual(
      new Set<String>{
        saved.Editors_Group_Id__c +
        '>' +
        saved.Admins_Group_Id__c,
        saved.Viewers_Group_Id__c +
        '>' +
        saved.Editors_Group_Id__c,
        saved.Admins_Group_Id__c +
        '>' +
        creator.Id
      },
      memberships
    );

    // Workspace shared: Edit -> Admins, Read -> Viewers
    Map<Id, String> accessByGroup = new Map<Id, String>();
    for (Workspace__Share s : [
      SELECT UserOrGroupId, AccessLevel
      FROM Workspace__Share
      WHERE
        ParentId = :ws.Id
        AND RowCause = :Schema.Workspace__Share.RowCause.Workspace_Access__c
      WITH SYSTEM_MODE
    ]) {
      accessByGroup.put(s.UserOrGroupId, s.AccessLevel);
    }
    Assert.areEqual(
      new Map<Id, String>{
        saved.Admins_Group_Id__c => 'Edit',
        saved.Viewers_Group_Id__c => 'Read'
      },
      accessByGroup
    );
  }

  @IsTest
  static void twoHundredWorkspacesInOneTransaction() {
    User creator = PmimpTestData.createUser('Bulk', PmimpTestData.CREATOR);
    System.runAs(creator) {
      Test.startTest();
      WorkspaceService.instance.createWorkspaces(requests(200));
      Test.stopTest();
    }
    PmimpTestData.runChainedGroupSync();

    Assert.areEqual(200, [SELECT COUNT() FROM Workspace__c WITH SYSTEM_MODE]);
    // Groups are setup data and not isolated in tests: count only these workspaces' groups.
    Set<String> groupNames = new Set<String>();
    for (Workspace__c ws : [SELECT Id FROM Workspace__c WITH SYSTEM_MODE]) {
      for (String suffix : SharingService.GROUP_SUFFIXES) {
        groupNames.add(SharingService.groupDeveloperName(ws.Id, suffix));
      }
    }
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Workspace_Member__c
        WHERE Role__c = 'Owner' AND User__c = :creator.Id
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Workspace__c
        WHERE
          Admins_Group_Id__c != NULL
          AND Editors_Group_Id__c != NULL
          AND Viewers_Group_Id__c != NULL
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      600,
      [
        SELECT COUNT()
        FROM Group
        WHERE DeveloperName IN :groupNames
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      400,
      [
        SELECT COUNT()
        FROM Workspace__Share
        WHERE RowCause = :Schema.Workspace__Share.RowCause.Workspace_Access__c
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void userWithoutCreatePermissionIsForbidden() {
    User plain = PmimpTestData.createUser('Plain', PmimpTestData.USER);
    System.runAs(plain) {
      try {
        WorkspaceService.instance.createWorkspaces(requests(1));
        Assert.fail('expected ForbiddenException');
      } catch (ForbiddenException e) {
        Assert.areEqual(ErrorCodes.FORBIDDEN, e.getCode());
        Assert.areEqual(
          System.Label.PMIMP_Error_Create_Workspace_Forbidden,
          e.getMessage()
        );
      }
    }
    Assert.areEqual(0, [SELECT COUNT() FROM Workspace__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void insertRunsInUserMode() {
    // Custom permission without Create on Workspace__c: the permission check passes, the
    // USER_MODE insert must still be refused.
    User u = PmimpTestData.createUser('NoCreate', PmimpTestData.USER);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      PermissionSet ps = new PermissionSet(
        Name = 'PMIMP_Test_Create_Perm_Only',
        Label = 'Test create perm only'
      );
      insert ps;
      CustomPermission cp = [
        SELECT Id
        FROM CustomPermission
        WHERE DeveloperName = :WorkspaceService.CREATE_PERMISSION
      ];
      insert new SetupEntityAccess(ParentId = ps.Id, SetupEntityId = cp.Id);
      insert new PermissionSetAssignment(
        AssigneeId = u.Id,
        PermissionSetId = ps.Id
      );
    }
    System.runAs(u) {
      try {
        WorkspaceService.instance.createWorkspaces(requests(1));
        Assert.fail('USER_MODE insert must enforce Create on Workspace__c');
      } catch (Exception e) {
        Assert.isFalse(
          e instanceof ForbiddenException,
          'the custom permission check passed'
        );
      }
    }
    Assert.areEqual(0, [SELECT COUNT() FROM Workspace__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void blankNameIsRejectedWithRowIndex() {
    User creator = PmimpTestData.createUser('Creator', PmimpTestData.CREATOR);
    List<WorkspaceService.NewWorkspace> input = requests(3);
    input[1].name = '   ';
    System.runAs(creator) {
      try {
        WorkspaceService.instance.createWorkspaces(input);
        Assert.fail('expected ValidationException');
      } catch (ValidationException e) {
        Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
        Assert.areEqual('name', e.getField());
        Assert.areEqual(1, e.getDetails().get('rowIndex'));
      }
    }
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Workspace__c WITH SYSTEM_MODE],
      'nothing is inserted'
    );
  }

  @IsTest
  static void emptyInputCreatesNothing() {
    User creator = PmimpTestData.createUser('Creator', PmimpTestData.CREATOR);
    System.runAs(creator) {
      Assert.areEqual(
        0,
        WorkspaceService.instance.createWorkspaces(null).size()
      );
      Assert.areEqual(
        0,
        WorkspaceService.instance.createWorkspaces(requests(0)).size()
      );
    }
  }

  @IsTest
  static void triggerRejectsBlankNameFromAnySource() {
    try {
      insert new Workspace__c(Name = ' ');
      Assert.fail('expected DmlException');
    } catch (DmlException e) {
      ErrorDto dto = ErrorDto.fromException(e);
      Assert.areEqual(ErrorCodes.VALIDATION, dto.code);
      Assert.areEqual(
        System.Label.PMIMP_Error_Workspace_Name_Required,
        dto.message
      );
    }
  }
}
