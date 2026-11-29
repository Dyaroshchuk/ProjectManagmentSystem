@IsTest
private class MembershipServiceTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    for (String lastName : new List<String>{ 'Alice', 'Bob', 'Vera', 'Otto' }) {
      PmimpTestData.createUser(lastName, PmimpTestData.USER);
    }
    PmimpTestData.createWorkspace(owner, 'Team');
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

  private static Workspace__c workspace() {
    return [
      SELECT Id, OwnerId
      FROM Workspace__c
      WHERE Name = 'Team'
      WITH SYSTEM_MODE
      LIMIT 1
    ];
  }

  private static Workspace_Member__c memberOf(Id workspaceId, Id userId) {
    return [
      SELECT Id, Role__c, Status__c, Removed_At__c
      FROM Workspace_Member__c
      WHERE Workspace__c = :workspaceId AND User__c = :userId
      WITH SYSTEM_MODE
    ];
  }

  // Owner adds members (and their groups are synced), returns the members by last name.
  private static Map<String, Workspace_Member__c> addAs(
    User caller,
    Map<String, String> roleByLastName
  ) {
    Workspace__c ws = workspace();
    List<MembershipService.NewMember> requests = new List<MembershipService.NewMember>();
    for (String lastName : roleByLastName.keySet()) {
      requests.add(
        new MembershipService.NewMember(
          ws.Id,
          user(lastName).Id,
          roleByLastName.get(lastName)
        )
      );
    }
    List<Workspace_Member__c> added;
    System.runAs(caller) {
      added = MembershipService.instance.addMembers(requests);
    }
    PmimpTestData.syncMemberGroups(
      new Map<Id, Workspace_Member__c>(added).keySet()
    );
    Map<String, Workspace_Member__c> result = new Map<String, Workspace_Member__c>();
    Integer i = 0;
    for (String lastName : roleByLastName.keySet()) {
      result.put(lastName, added[i++]);
    }
    return result;
  }

  private static PmimpException expectFailure(FailingAction action) {
    try {
      action.run();
    } catch (PmimpException e) {
      return e;
    }
    Assert.fail('expected a PmimpException');
    return null;
  }

  private interface FailingAction {
    /**
     * @description Calls the service method expected to fail.
     */
    void run();
  }

  // ---- Add / roles map to groups (AC) ------------------------------------------

  @IsTest
  static void ownerAddsMembersIntoTheGroupOfTheirRole() {
    Workspace__c ws = workspace();
    Map<String, String> roles = new Map<String, String>{
      'Alice' => 'Admin',
      'Bob' => 'Member',
      'Vera' => 'Viewer'
    };
    List<MembershipService.NewMember> requests = new List<MembershipService.NewMember>();
    for (String lastName : roles.keySet()) {
      requests.add(
        new MembershipService.NewMember(
          ws.Id,
          user(lastName).Id,
          roles.get(lastName)
        )
      );
    }
    System.runAs(user('Owner')) {
      Test.startTest();
      MembershipService.instance.addMembers(requests);
      Test.stopTest(); // the member trigger's SYNC_MEMBERS job runs here
    }
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(ws.Id, user('Alice').Id)
    );
    Assert.areEqual(
      new Set<String>{ 'Editors' },
      PmimpTestData.groupsOf(ws.Id, user('Bob').Id)
    );
    Assert.areEqual(
      new Set<String>{ 'Viewers' },
      PmimpTestData.groupsOf(ws.Id, user('Vera').Id)
    );
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(ws.Id, user('Owner').Id)
    );
    Assert.areEqual('Active', memberOf(ws.Id, user('Bob').Id).Status__c);
  }

  @IsTest
  static void adminCanAddMembersThroughGroupAccess() {
    addAs(user('Owner'), new Map<String, String>{ 'Alice' => 'Admin' });
    addAs(user('Alice'), new Map<String, String>{ 'Otto' => 'Viewer' });
    Assert.areEqual(
      'Viewer',
      memberOf(workspace().Id, user('Otto').Id).Role__c
    );
  }

  @IsTest
  static void memberAndOutsiderCannotManage() {
    addAs(user('Owner'), new Map<String, String>{ 'Bob' => 'Member' });
    AddAction addOtto = new AddAction(
      workspace().Id,
      user('Otto').Id,
      'Viewer'
    );
    System.runAs(user('Bob')) {
      Assert.areEqual(
        ErrorCodes.FORBIDDEN,
        expectFailure(addOtto).getCode(),
        'Member'
      );
    }
    System.runAs(user('Otto')) {
      Assert.areEqual(
        ErrorCodes.FORBIDDEN,
        expectFailure(addOtto).getCode(),
        'outsider'
      );
    }
  }

  @IsTest
  static void syncTouchesOnlyTheMembersOwnWorkspace() {
    // Bob is a Member in "Team" and a Viewer in "Other"; changing his role in Team must
    // leave his group in Other alone.
    Workspace__c other = PmimpTestData.createWorkspace(user('Owner'), 'Other');
    Workspace_Member__c bobInTeam = addAs(
        user('Owner'),
        new Map<String, String>{ 'Bob' => 'Member' }
      )
      .get('Bob');
    List<Workspace_Member__c> bobInOther;
    System.runAs(user('Owner')) {
      bobInOther = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(other.Id, user('Bob').Id, 'Viewer')
        }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ bobInOther[0].Id });
    System.runAs(user('Owner')) {
      MembershipService.instance.changeRoles(
        new Map<Id, String>{ bobInTeam.Id => 'Admin' }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ bobInTeam.Id });
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(workspace().Id, user('Bob').Id)
    );
    Assert.areEqual(
      new Set<String>{ 'Viewers' },
      PmimpTestData.groupsOf(other.Id, user('Bob').Id)
    );
  }

  @IsTest
  static void changeRoleMovesTheUserToAnotherGroup() {
    Workspace_Member__c bob = addAs(
        user('Owner'),
        new Map<String, String>{ 'Bob' => 'Member' }
      )
      .get('Bob');
    System.runAs(user('Owner')) {
      MembershipService.instance.changeRoles(
        new Map<Id, String>{ bob.Id => 'Viewer' }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ bob.Id });
    Assert.areEqual(
      new Set<String>{ 'Viewers' },
      PmimpTestData.groupsOf(workspace().Id, user('Bob').Id)
    );
  }

  @IsTest
  static void removeIsSoftAndLeavesAllGroups() {
    Workspace_Member__c bob = addAs(
        user('Owner'),
        new Map<String, String>{ 'Bob' => 'Member' }
      )
      .get('Bob');
    System.runAs(user('Owner')) {
      MembershipService.instance.removeMembers(new Set<Id>{ bob.Id });
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ bob.Id });
    Workspace_Member__c removed = memberOf(workspace().Id, user('Bob').Id);
    Assert.areEqual('Removed', removed.Status__c);
    Assert.isNotNull(removed.Removed_At__c);
    Assert.isTrue(
      PmimpTestData.groupsOf(workspace().Id, user('Bob').Id).isEmpty()
    );
  }

  @IsTest
  static void reAddingARemovedUserReactivatesTheSameRecord() {
    Workspace_Member__c bob = addAs(
        user('Owner'),
        new Map<String, String>{ 'Bob' => 'Member' }
      )
      .get('Bob');
    System.runAs(user('Owner')) {
      MembershipService.instance.removeMembers(new Set<Id>{ bob.Id });
    }
    Workspace_Member__c again = addAs(
        user('Owner'),
        new Map<String, String>{ 'Bob' => 'Admin' }
      )
      .get('Bob');

    Assert.areEqual(bob.Id, again.Id, 'the removed record is reused');
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Workspace_Member__c
        WHERE User__c = :user('Bob').Id
        WITH SYSTEM_MODE
      ],
      'one record per user and workspace'
    );
    Workspace_Member__c reloaded = memberOf(workspace().Id, user('Bob').Id);
    Assert.areEqual('Active', reloaded.Status__c);
    Assert.areEqual('Admin', reloaded.Role__c);
    Assert.isNull(reloaded.Removed_At__c);
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(workspace().Id, user('Bob').Id)
    );
  }

  @IsTest
  static void activeMemberAndDuplicateRequestsAreRejected() {
    addAs(user('Owner'), new Map<String, String>{ 'Bob' => 'Member' });
    final Id wsId = workspace().Id;
    final Id bobId = user('Bob').Id;
    final Id veraId = user('Vera').Id;
    System.runAs(user('Owner')) {
      try {
        MembershipService.instance.addMembers(
          new List<MembershipService.NewMember>{
            new MembershipService.NewMember(wsId, bobId, 'Viewer')
          }
        );
        Assert.fail('Bob is already active');
      } catch (ValidationException e) {
        Assert.areEqual(
          System.Label.PMIMP_Error_Already_Member,
          e.getMessage()
        );
        Assert.areEqual(0, e.getDetails().get('rowIndex'));
      }
      try {
        MembershipService.instance.addMembers(
          new List<MembershipService.NewMember>{
            new MembershipService.NewMember(wsId, veraId, 'Viewer'),
            new MembershipService.NewMember(wsId, veraId, 'Member')
          }
        );
        Assert.fail('the same user twice in one request');
      } catch (ValidationException e) {
        Assert.areEqual(1, e.getDetails().get('rowIndex'));
      }
    }
  }

  @IsTest
  static void inactiveUsersCannotBeAdded() {
    User otto = user('Otto');
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = otto.Id, IsActive = false);
    }
    final Id wsId = workspace().Id;
    System.runAs(user('Owner')) {
      try {
        MembershipService.instance.addMembers(
          new List<MembershipService.NewMember>{
            new MembershipService.NewMember(wsId, otto.Id, 'Viewer')
          }
        );
        Assert.fail('expected ValidationException');
      } catch (ValidationException e) {
        Assert.areEqual(System.Label.PMIMP_Error_User_Inactive, e.getMessage());
        Assert.areEqual('userId', e.getField());
      }
    }
  }

  // ---- Single Owner ------------------------------------------------------------

  @IsTest
  static void lastOwnerCannotBeRemovedOrDemoted() {
    final Id ownerMemberId = memberOf(workspace().Id, user('Owner').Id).Id;
    System.runAs(user('Owner')) {
      PmimpException removeError = expectFailure(
        new RemoveAction(ownerMemberId)
      );
      Assert.areEqual(ErrorCodes.LAST_OWNER, removeError.getCode());
      Assert.areEqual(
        System.Label.PMIMP_Error_Last_Owner,
        removeError.getMessage()
      );

      PmimpException demoteError = expectFailure(
        new ChangeRoleAction(ownerMemberId, 'Admin')
      );
      Assert.areEqual(ErrorCodes.LAST_OWNER, demoteError.getCode());
    }
    Assert.areEqual(
      'Owner',
      memberOf(workspace().Id, user('Owner').Id).Role__c
    );
  }

  @IsTest
  static void lastOwnerRuleHoldsForDirectDml() {
    Id ownerMemberId = memberOf(workspace().Id, user('Owner').Id).Id;
    System.runAs(user('Owner')) {
      try {
        update new Workspace_Member__c(
          Id = ownerMemberId,
          Status__c = 'Removed'
        );
        Assert.fail('expected DmlException');
      } catch (DmlException e) {
        Assert.areEqual(ErrorCodes.LAST_OWNER, ErrorDto.fromException(e).code);
      }
    }
  }

  @IsTest
  static void nobodyBecomesASecondOwner() {
    Workspace_Member__c alice = addAs(
        user('Owner'),
        new Map<String, String>{ 'Alice' => 'Admin' }
      )
      .get('Alice');
    final Id wsId = workspace().Id;
    final Id bobId = user('Bob').Id;
    System.runAs(user('Owner')) {
      PmimpException roleError = expectFailure(
        new ChangeRoleAction(alice.Id, 'Owner')
      );
      Assert.areEqual(ErrorCodes.VALIDATION, roleError.getCode());
      Assert.areEqual(
        System.Label.PMIMP_Error_Single_Owner,
        roleError.getMessage()
      );

      PmimpException addError = expectFailure(
        new AddAction(wsId, bobId, 'Owner')
      );
      Assert.areEqual(
        System.Label.PMIMP_Error_Single_Owner,
        addError.getMessage()
      );
    }
  }

  // ---- Transfer ownership ------------------------------------------------------

  @IsTest
  static void transferSwapsOwnerAndAdmin() {
    addAs(user('Owner'), new Map<String, String>{ 'Alice' => 'Member' });
    Workspace__c ws = workspace();
    System.runAs(user('Owner')) {
      MembershipService.instance.transferOwnership(ws.Id, user('Alice').Id);
    }
    Assert.areEqual(user('Alice').Id, workspace().OwnerId);
    Workspace_Member__c alice = memberOf(ws.Id, user('Alice').Id);
    Workspace_Member__c previous = memberOf(ws.Id, user('Owner').Id);
    Assert.areEqual('Owner', alice.Role__c);
    Assert.areEqual('Admin', previous.Role__c);

    PmimpTestData.syncMemberGroups(new Set<Id>{ alice.Id, previous.Id });
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(ws.Id, user('Alice').Id)
    );
    Assert.areEqual(
      new Set<String>{ 'Admins' },
      PmimpTestData.groupsOf(ws.Id, user('Owner').Id)
    );
  }

  @IsTest
  static void adminMayTransfer() {
    addAs(
      user('Owner'),
      new Map<String, String>{ 'Alice' => 'Admin', 'Bob' => 'Member' }
    );
    System.runAs(user('Alice')) {
      MembershipService.instance.transferOwnership(
        workspace().Id,
        user('Bob').Id
      );
    }
    Assert.areEqual(user('Bob').Id, workspace().OwnerId);
  }

  @IsTest
  static void transferNeedsAnActiveMemberAndAManager() {
    addAs(user('Owner'), new Map<String, String>{ 'Bob' => 'Member' });
    final Id wsId = workspace().Id;
    final Id ottoId = user('Otto').Id;
    System.runAs(user('Owner')) {
      PmimpException notMember = expectFailure(
        new TransferAction(wsId, ottoId)
      );
      Assert.areEqual(ErrorCodes.VALIDATION, notMember.getCode());
      Assert.areEqual(
        System.Label.PMIMP_Error_New_Owner_Not_Member,
        notMember.getMessage()
      );
    }
    System.runAs(user('Bob')) {
      PmimpException forbidden = expectFailure(
        new TransferAction(wsId, user('Bob').Id)
      );
      Assert.areEqual(ErrorCodes.FORBIDDEN, forbidden.getCode());
    }
    Assert.areEqual(user('Owner').Id, workspace().OwnerId);
  }

  @IsTest
  static void ownerChangeFromAnySourceSwapsRoles() {
    addAs(user('Owner'), new Map<String, String>{ 'Vera' => 'Viewer' });
    Workspace__c ws = workspace();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Database.update(
        new Workspace__c(Id = ws.Id, OwnerId = user('Vera').Id),
        System.AccessLevel.SYSTEM_MODE
      );
    }
    Assert.areEqual('Owner', memberOf(ws.Id, user('Vera').Id).Role__c);
    Assert.areEqual('Admin', memberOf(ws.Id, user('Owner').Id).Role__c);
  }

  // ---- Bulk and edge cases -----------------------------------------------------

  @IsTest
  static void twoHundredMembersInOneCall() {
    List<User> users = PmimpTestData.createUsers(
      'Bulk',
      200,
      PmimpTestData.USER
    );
    Workspace__c ws = workspace();
    List<MembershipService.NewMember> requests = new List<MembershipService.NewMember>();
    for (User u : users) {
      requests.add(new MembershipService.NewMember(ws.Id, u.Id, 'Viewer'));
    }
    System.runAs(user('Owner')) {
      Test.startTest();
      Assert.areEqual(
        200,
        MembershipService.instance.addMembers(requests).size()
      );
      Test.stopTest();
    }
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Workspace_Member__c
        WHERE Role__c = 'Viewer' AND Workspace__c = :ws.Id
        WITH SYSTEM_MODE
      ]
    );
    String viewers = WorkspaceGroups.developerName(ws.Id, 'Viewers');
    Assert.areEqual(
      201, // 200 viewers + the nested Editors group
      [
        SELECT COUNT()
        FROM GroupMember
        WHERE Group.DeveloperName = :viewers
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void emptyInputsAndUnknownMembers() {
    System.runAs(user('Owner')) {
      Assert.isTrue(MembershipService.instance.addMembers(null).isEmpty());
      MembershipService.instance.changeRoles(new Map<Id, String>());
      MembershipService.instance.removeMembers(new Set<Id>());
    }
    Id invisible = memberOf(workspace().Id, user('Owner').Id).Id;
    System.runAs(user('Otto')) {
      try {
        MembershipService.instance.removeMembers(new Set<Id>{ invisible });
        Assert.fail('outsider must not even see the member');
      } catch (NotFoundException e) {
        Assert.areEqual(ErrorCodes.NOT_FOUND, e.getCode());
      }
    }
  }

  // ---- Actions for expectFailure ------------------------------------------------

  private class RemoveAction implements FailingAction {
    private final Id memberId;
    RemoveAction(Id memberId) {
      this.memberId = memberId;
    }
    /**
     * @description Runs the action.
     */
    public void run() {
      MembershipService.instance.removeMembers(new Set<Id>{ memberId });
    }
  }

  private class ChangeRoleAction implements FailingAction {
    private final Id memberId;
    private final String role;
    ChangeRoleAction(Id memberId, String role) {
      this.memberId = memberId;
      this.role = role;
    }
    /**
     * @description Runs the action.
     */
    public void run() {
      MembershipService.instance.changeRoles(
        new Map<Id, String>{ memberId => role }
      );
    }
  }

  private class AddAction implements FailingAction {
    private final Id workspaceId;
    private final Id userId;
    private final String role;
    AddAction(Id workspaceId, Id userId, String role) {
      this.workspaceId = workspaceId;
      this.userId = userId;
      this.role = role;
    }
    /**
     * @description Runs the action.
     */
    public void run() {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(workspaceId, userId, role)
        }
      );
    }
  }

  private class TransferAction implements FailingAction {
    private final Id workspaceId;
    private final Id newOwnerId;
    TransferAction(Id workspaceId, Id newOwnerId) {
      this.workspaceId = workspaceId;
      this.newOwnerId = newOwnerId;
    }
    /**
     * @description Runs the action.
     */
    public void run() {
      MembershipService.instance.transferOwnership(workspaceId, newOwnerId);
    }
  }
}
