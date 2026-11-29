@IsTest
private class WorkspaceMemberTriggerTest {
  /** Workspace owned by a PMIMP creator; tests run as that owner (realistic access path). */
  private static User owner;
  private static Workspace__c workspace;

  private static void setup() {
    owner = PmimpTestData.createUser('Owner', PmimpTestData.CREATOR);
    workspace = new Workspace__c(Name = 'Members');
    System.runAs(owner) {
      insert workspace;
    }
  }

  private static Workspace_Member__c reload(Id memberId) {
    return [
      SELECT Status__c, Joined_At__c, Removed_At__c, Unique_Key__c
      FROM Workspace_Member__c
      WHERE Id = :memberId
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void insertFillsKeyStatusAndJoinTime() {
    setup();
    User u = PmimpTestData.createUser('Member', PmimpTestData.USER);
    Workspace_Member__c m = new Workspace_Member__c(
      Workspace__c = workspace.Id,
      User__c = u.Id,
      Role__c = 'Member'
    );
    System.runAs(owner) {
      insert m;
    }
    m = reload(m.Id);
    Assert.areEqual('Active', m.Status__c);
    Assert.isNotNull(m.Joined_At__c);
    Assert.isNull(m.Removed_At__c);
    Assert.areEqual(workspace.Id + ':' + u.Id, m.Unique_Key__c);
  }

  @IsTest
  static void ownerMemberIsCreatedWithTheWorkspace() {
    setup();
    Workspace_Member__c ownerMember = [
      SELECT User__c, Role__c, Status__c, Unique_Key__c
      FROM Workspace_Member__c
      WHERE Workspace__c = :workspace.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(owner.Id, ownerMember.User__c);
    Assert.areEqual(
      WorkspaceMemberTriggerHandler.ROLE_OWNER,
      ownerMember.Role__c
    );
    Assert.areEqual(
      WorkspaceMemberTriggerHandler.STATUS_ACTIVE,
      ownerMember.Status__c
    );
  }

  @IsTest
  static void statusChangesStampTimes() {
    setup();
    User u = PmimpTestData.createUser('Member', PmimpTestData.USER);
    Workspace_Member__c m = new Workspace_Member__c(
      Workspace__c = workspace.Id,
      User__c = u.Id,
      Role__c = 'Viewer'
    );
    System.runAs(owner) {
      insert m;
      // Update only the changed field: the master-detail Workspace__c isn't updateable,
      // and user-mode DML rejects it if it is sent.
      update new Workspace_Member__c(Id = m.Id, Status__c = 'Removed');
    }
    Assert.isNotNull(reload(m.Id).Removed_At__c);

    System.runAs(owner) {
      update new Workspace_Member__c(Id = m.Id, Status__c = 'Active');
    }
    Workspace_Member__c back = reload(m.Id);
    Assert.isNull(back.Removed_At__c, 'reactivation clears the removal time');
    Assert.isNotNull(back.Joined_At__c);
  }

  @IsTest
  static void userAndRoleAreRequired() {
    setup();
    List<Database.SaveResult> results;
    System.runAs(owner) {
      results = Database.insert(
        new List<Workspace_Member__c>{
          new Workspace_Member__c(
            Workspace__c = workspace.Id,
            Role__c = 'Member'
          ),
          new Workspace_Member__c(
            Workspace__c = workspace.Id,
            User__c = owner.Id
          )
        },
        false
      );
    }
    ErrorDto noUser = ErrorDto.fromDatabaseError(results[0].getErrors()[0]);
    Assert.areEqual(ErrorCodes.VALIDATION, noUser.code);
    Assert.areEqual(
      System.Label.PMIMP_Error_Member_User_Required,
      noUser.message
    );
    ErrorDto noRole = ErrorDto.fromDatabaseError(results[1].getErrors()[0]);
    Assert.areEqual(ErrorCodes.VALIDATION, noRole.code);
    Assert.areEqual(
      System.Label.PMIMP_Error_Member_Role_Required,
      noRole.message
    );
  }

  @IsTest
  static void oneMembershipPerUserAndWorkspace() {
    setup(); // the owner is already a member
    System.runAs(owner) {
      try {
        insert new Workspace_Member__c(
          Workspace__c = workspace.Id,
          User__c = owner.Id,
          Role__c = 'Viewer'
        );
        Assert.fail('expected a duplicate Unique_Key__c');
      } catch (DmlException e) {
        Assert.areEqual(System.StatusCode.DUPLICATE_VALUE, e.getDmlType(0));
      }
    }
  }
}
