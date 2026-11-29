@IsTest
private class GroupSyncTest {
  // Business data is created as a PMIMP user; group setup (setup objects) runs in a
  // separate runAs block, as it runs in its own queueable in production (no mixed DML).
  private static Map<Id, SharingService.WorkspaceGroups> createGroups(
    Id workspaceId
  ) {
    Map<Id, SharingService.WorkspaceGroups> groups;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      groups = SharingService.instance.createWorkspaceGroups(
        new Set<Id>{ workspaceId }
      );
    }
    return groups;
  }

  // Workspace owned by owner, plus one member per role in userByRole.
  private static Workspace__c workspaceWithMembers(
    User owner,
    String name,
    Map<String, User> userByRole
  ) {
    Workspace__c ws = new Workspace__c(Name = name);
    System.runAs(owner) {
      insert ws; // trigger adds the Owner member; its queued job doesn't run without stopTest
      List<Workspace_Member__c> members = new List<Workspace_Member__c>();
      for (String role : userByRole.keySet()) {
        members.add(
          new Workspace_Member__c(
            Workspace__c = ws.Id,
            User__c = userByRole.get(role).Id,
            Role__c = role
          )
        );
      }
      insert members;
    }
    return ws;
  }

  private static Set<Id> membersOf(Id groupId) {
    Set<Id> ids = new Set<Id>();
    for (GroupMember gm : [
      SELECT UserOrGroupId
      FROM GroupMember
      WHERE GroupId = :groupId
      WITH SYSTEM_MODE
    ]) {
      ids.add(gm.UserOrGroupId);
    }
    return ids;
  }

  // Groups are setup data and not isolated in tests: count only this workspace's groups.
  private static Set<String> groupNames(Id workspaceId) {
    Set<String> names = new Set<String>();
    for (String suffix : SharingService.GROUP_SUFFIXES) {
      names.add(SharingService.groupDeveloperName(workspaceId, suffix));
    }
    return names;
  }

  private static Integer groupMemberCount(Id workspaceId) {
    Set<String> names = groupNames(workspaceId);
    return [
      SELECT COUNT()
      FROM GroupMember
      WHERE Group.DeveloperName IN :names
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void membersLandInTheGroupOfTheirRole() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    List<User> users = PmimpTestData.createUsers('Role', 3, PmimpTestData.USER);
    Workspace__c ws = workspaceWithMembers(
      owner,
      'Roles',
      new Map<String, User>{
        'Admin' => users[0],
        'Member' => users[1],
        'Viewer' => users[2]
      }
    );

    SharingService.WorkspaceGroups groups = createGroups(ws.Id).get(ws.Id);

    Assert.areEqual(
      new Set<Id>{ owner.Id, users[0].Id },
      membersOf(groups.adminsId),
      'Owner + Admin'
    );
    Assert.areEqual(
      new Set<Id>{ groups.adminsId, users[1].Id },
      membersOf(groups.editorsId),
      'Admins group + Member'
    );
    Assert.areEqual(
      new Set<Id>{ groups.editorsId, users[2].Id },
      membersOf(groups.viewersId),
      'Editors group + Viewer'
    );
  }

  @IsTest
  static void removedMembersGetNoGroup() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    User removedUser = PmimpTestData.createUser('Removed', PmimpTestData.USER);
    Workspace__c ws = workspaceWithMembers(
      owner,
      'Removed',
      new Map<String, User>{ 'Member' => removedUser }
    );
    System.runAs(owner) {
      Workspace_Member__c member = [
        SELECT Id
        FROM Workspace_Member__c
        WHERE User__c = :removedUser.Id
        WITH USER_MODE
      ];
      member.Status__c = 'Removed';
      update member;
    }

    SharingService.WorkspaceGroups groups = createGroups(ws.Id).get(ws.Id);
    Assert.isFalse(membersOf(groups.editorsId).contains(removedUser.Id));
    Assert.isTrue(membersOf(groups.adminsId).contains(owner.Id));
  }

  @IsTest
  static void groupCreationIsIdempotent() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    Workspace__c ws = workspaceWithMembers(
      owner,
      'Twice',
      new Map<String, User>()
    );
    SharingService.WorkspaceGroups first = createGroups(ws.Id).get(ws.Id);
    Integer membersAfterFirst = groupMemberCount(ws.Id);
    Set<String> names = groupNames(ws.Id);

    SharingService.WorkspaceGroups second = createGroups(ws.Id).get(ws.Id);

    Assert.areEqual(first.adminsId, second.adminsId);
    Assert.areEqual(first.editorsId, second.editorsId);
    Assert.areEqual(first.viewersId, second.viewersId);
    Assert.areEqual(
      3,
      [
        SELECT COUNT()
        FROM Group
        WHERE DeveloperName IN :names
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(3, membersAfterFirst, 'two nesting rows + the owner');
    Assert.areEqual(
      membersAfterFirst,
      groupMemberCount(ws.Id),
      'no duplicate memberships'
    );
  }

  @IsTest
  static void groupNamesFitAndIdsLookUp() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    Workspace__c ws = workspaceWithMembers(
      owner,
      'A workspace name that is far longer than forty characters',
      new Map<String, User>()
    );
    SharingService.WorkspaceGroups groups = createGroups(ws.Id).get(ws.Id);
    Group admins = [
      SELECT Name, DeveloperName
      FROM Group
      WHERE Id = :groups.adminsId
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(
      SharingService.groupDeveloperName(ws.Id, 'Admins'),
      admins.DeveloperName
    );
    Assert.isTrue(admins.Name.length() <= 40, admins.Name);
    Assert.areEqual(groups.editorsId, groups.idForSuffix('Editors'));
    Assert.areEqual(groups.viewersId, groups.idForSuffix('Viewers'));
    Assert.isNull(groups.idForSuffix('Unknown'));
  }

  @IsTest
  static void emptyInputIsANoOp() {
    Assert.isTrue(
      SharingService.instance.createWorkspaceGroups(new Set<Id>()).isEmpty()
    );
    Assert.isTrue(
      SharingService.instance.createWorkspaceGroups(null).isEmpty()
    );
    SharingService.instance.applyWorkspaceGroups(null);
    GroupSyncQueueable.start(new Set<Id>());
    Assert.areEqual(0, Limits.getQueueableJobs());
  }

  // ---- GroupSyncQueueable ---------------------------------------------------

  private class FailingSharingService implements System.StubProvider {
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
      throw new IllegalArgumentException('sharing failed');
    }
  }

  @IsTest
  static void failedJobIsLoggedAndRethrown() {
    SharingService.instance = (SharingService) Test.createStub(
      SharingService.class,
      new FailingSharingService()
    );
    GroupSyncQueueable job = new GroupSyncQueueable(
      new Set<Id>{ UserInfo.getUserId() }
    );
    Assert.areEqual(GroupSyncQueueable.Phase.CREATE_GROUPS, job.getPhase());
    try {
      job.execute(null);
      Assert.fail('expected the failure to be rethrown');
    } catch (IllegalArgumentException e) {
      Assert.areEqual('sharing failed', e.getMessage());
    }
    Test.getEventBus().deliver();
    Log__c log = [
      SELECT Source__c, Message__c
      FROM Log__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Assert.areEqual('GroupSyncQueueable.CREATE_GROUPS', log.Source__c);
    Assert.areEqual('sharing failed', log.Message__c);
  }

  @IsTest
  @SuppressWarnings(
    'PMD.OperationWithLimitsInLoop'
  ) // fills the queueable limit on purpose
  static void noQueueableAllowanceIsLogged() {
    Integer free = Limits.getLimitQueueableJobs() - Limits.getQueueableJobs();
    for (Integer i = 0; i < free; i++) {
      System.enqueueJob(new GroupSyncQueueable(new Set<Id>()));
    }
    GroupSyncQueueable.start(new Set<Id>{ UserInfo.getUserId() });
    Test.getEventBus().deliver();
    Log__c log = [SELECT Source__c FROM Log__c WITH SYSTEM_MODE LIMIT 1];
    Assert.areEqual('GroupSyncQueueable.start', log.Source__c);
  }
}
