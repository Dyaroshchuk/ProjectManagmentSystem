@IsTest
private class OwnershipTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    User bob = PmimpTestData.createUser('Bob', PmimpTestData.USER);
    PmimpTestData.createUser('Otto', PmimpTestData.USER);
    List<Workspace__c> workspaces = new List<Workspace__c>{
      PmimpTestData.createWorkspace(owner, 'Team'),
      PmimpTestData.createWorkspace(owner, 'Other')
    };
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(workspaces[0].Id, bob.Id, 'Member'),
          new MembershipService.NewMember(workspaces[1].Id, bob.Id, 'Member')
        }
      );
    }
    PmimpTestData.createProject(owner, workspaces[0].Id, 'TEAM');
    PmimpTestData.createProject(owner, workspaces[1].Id, 'OTHR');
  }

  private static User user(String lastName) {
    return [
      SELECT Id
      FROM User
      WHERE LastName = :lastName AND Username LIKE '%@test.pmimp.example.com'
      WITH SYSTEM_MODE
      LIMIT 1
    ];
  }

  private static Workspace__c workspace(String name) {
    return [
      SELECT Id, OwnerId
      FROM Workspace__c
      WHERE Name = :name
      WITH SYSTEM_MODE
      LIMIT 1
    ];
  }

  private static Workspace_Member__c member(
    String workspaceName,
    String lastName
  ) {
    Id workspaceId = workspace(workspaceName).Id;
    Id userId = user(lastName).Id;
    return [
      SELECT Id, Role__c, Status__c
      FROM Workspace_Member__c
      WHERE Workspace__c = :workspaceId AND User__c = :userId
      WITH SYSTEM_MODE
    ];
  }

  // Work Items owned by a user, in the workspace's project, inserted in system mode.
  private static List<Work_Item__c> itemsOwnedBy(
    Id ownerId,
    Id workspaceId,
    Integer count
  ) {
    Id projectId = [
      SELECT Id
      FROM Project__c
      WHERE Workspace__c = :workspaceId
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .Id;
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < count; i++) {
      items.add(
        new Work_Item__c(
          Title__c = 'Item ' + i,
          Project__c = projectId,
          OwnerId = ownerId
        )
      );
    }
    Database.insert(items, System.AccessLevel.SYSTEM_MODE);
    return items;
  }

  private static Integer ownedCount(Id ownerId, Id workspaceId) {
    return [
      SELECT COUNT()
      FROM Work_Item__c
      WHERE OwnerId = :ownerId AND Workspace__c = :workspaceId
      WITH SYSTEM_MODE
    ];
  }

  private static void removeBobFromTeam() {
    System.runAs(user('Owner')) {
      MembershipService.instance.removeMembers(
        new Set<Id>{ member('Team', 'Bob').Id }
      );
    }
  }

  // ---- OwnershipTransferQueueable ----------------------------------------------

  @IsTest
  static void removedMembersItemsGoToTheWorkspaceOwner() {
    Workspace__c team = workspace('Team');
    Workspace__c other = workspace('Other');
    itemsOwnedBy(user('Bob').Id, team.Id, 2);
    itemsOwnedBy(user('Bob').Id, other.Id, 1);
    removeBobFromTeam();

    Id cursor = OwnershipService.instance.reassignOwnedRecords(
      new Set<Id>{ member('Team', 'Bob').Id },
      100,
      null
    );

    Assert.isNull(cursor, 'one page was enough');
    Assert.areEqual(0, ownedCount(user('Bob').Id, team.Id));
    Assert.areEqual(2, ownedCount(team.OwnerId, team.Id));
    Assert.areEqual(
      1,
      ownedCount(user('Bob').Id, other.Id),
      'Bob is still a member of Other'
    );
  }

  @IsTest
  static void activeMembersKeepTheirItems() {
    Workspace__c team = workspace('Team');
    itemsOwnedBy(user('Bob').Id, team.Id, 1);
    OwnershipService.instance.reassignOwnedRecords(
      new Set<Id>{ member('Team', 'Bob').Id },
      100,
      null
    );
    Assert.areEqual(
      1,
      ownedCount(user('Bob').Id, team.Id),
      'Bob is not removed'
    );
  }

  @IsTest
  static void largeVolumesAreReassignedPageByPage() {
    Workspace__c team = workspace('Team');
    itemsOwnedBy(user('Bob').Id, team.Id, 5);
    removeBobFromTeam();
    Set<Id> memberIds = new Set<Id>{ member('Team', 'Bob').Id };

    Integer pages = 0;
    Id cursor = null;
    do {
      cursor = OwnershipService.instance.reassignOwnedRecords(
        memberIds,
        2,
        cursor
      );
      pages++;
    } while (cursor != null && pages < 10);

    Assert.areEqual(3, pages, '2 + 2 + 1');
    Assert.areEqual(5, ownedCount(team.OwnerId, team.Id));
  }

  @IsTest
  static void fullPageChainsTheNextJob() {
    Workspace__c team = workspace('Team');
    itemsOwnedBy(user('Bob').Id, team.Id, 3);
    removeBobFromTeam();
    OwnershipTransferQueueable.pageSize = 2;
    Test.startTest();
    OwnershipTransferQueueable.start(new Set<Id>{ member('Team', 'Bob').Id });
    Test.stopTest();
    Assert.areEqual(2, ownedCount(team.OwnerId, team.Id), 'first page');
    List<Queueable> next = AsyncJobs.takeChained();
    // The page chains its follow-up; the member sync started by the removal chains one too.
    Assert.isFalse(next.isEmpty(), 'a full page chains the next job');
    for (Queueable job : next) {
      Assert.isInstanceOfType(job, OwnershipTransferQueueable.class);
    }
  }

  @IsTest
  static void removingAMemberEndsInOwnershipTransfer() {
    Workspace__c team = workspace('Team');
    itemsOwnedBy(user('Bob').Id, team.Id, 2);
    Test.startTest();
    removeBobFromTeam(); // member trigger -> SYNC_MEMBERS job
    Test.stopTest(); // SYNC_MEMBERS runs and chains the ownership transfer
    List<Queueable> jobs = PmimpTestData.runChainedJobs();
    Assert.isInstanceOfType(jobs[0], OwnershipTransferQueueable.class);
    Assert.areEqual(2, ownedCount(team.OwnerId, team.Id));
  }

  // ---- Deactivated users ------------------------------------------------------

  @IsTest
  static void deactivatedUserIsRemovedFromEveryWorkspace() {
    Test.startTest();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = user('Bob').Id, IsActive = false);
    }
    Test.stopTest(); // MemberRemovalQueueable
    Assert.areEqual('Removed', member('Team', 'Bob').Status__c);
    Assert.areEqual('Removed', member('Other', 'Bob').Status__c);
  }

  @IsTest
  static void deactivatedOwnerKeepsOwnershipAndIsReported() {
    Test.startTest();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = user('Owner').Id, IsActive = false);
    }
    Test.stopTest();
    Test.getEventBus().deliver();
    Assert.areEqual(
      'Active',
      member('Team', 'Owner').Status__c,
      'ownership changes only by transfer'
    );
    Assert.areEqual('Owner', member('Team', 'Owner').Role__c);
    Log__c warning = [
      SELECT Type__c, Source__c
      FROM Log__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Assert.areEqual(Logger.TYPE_WARN, warning.Type__c);
    Assert.areEqual('MemberRemovalQueueable.execute', warning.Source__c);
  }

  @IsTest
  static void otherUserChangesStartNothing() {
    Integer jobsBefore = Limits.getQueueableJobs();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = user('Bob').Id, Title = 'Engineer');
      update new User(Id = user('Otto').Id, IsActive = false); // not a member anywhere
    }
    Assert.areEqual(jobsBefore, Limits.getQueueableJobs());
  }

  // ---- Failures are logged ------------------------------------------------------

  private class FailingOwnershipService implements System.StubProvider {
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
      throw new IllegalArgumentException('cleanup failed');
    }
  }

  @IsTest
  static void failedJobsAreLoggedAndRethrown() {
    OwnershipService.instance = (OwnershipService) Test.createStub(
      OwnershipService.class,
      new FailingOwnershipService()
    );
    Set<Id> ids = new Set<Id>{ UserInfo.getUserId() };
    List<Queueable> jobs = new List<Queueable>{
      new MemberRemovalQueueable(ids),
      new OwnershipTransferQueueable(ids)
    };
    for (Queueable job : jobs) {
      try {
        job.execute(null);
        Assert.fail('expected the failure to be rethrown');
      } catch (IllegalArgumentException e) {
        Assert.areEqual('cleanup failed', e.getMessage());
      }
    }
    Test.getEventBus().deliver();
    Set<String> sources = new Set<String>();
    for (Log__c log : [SELECT Source__c FROM Log__c WITH SYSTEM_MODE]) {
      sources.add(log.Source__c);
    }
    Assert.areEqual(
      new Set<String>{
        'MemberRemovalQueueable.execute',
        'OwnershipTransferQueueable.execute'
      },
      sources
    );
  }
}
