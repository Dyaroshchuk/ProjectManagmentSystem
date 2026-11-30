/**
 * Proof of workspace isolation (task 1.8, HLD/LLD section 6). Must stay green forever.
 *
 * Two workspaces, A and B, each with a project, a work item and an activity log, built
 * through the real paths (services, triggers, group sync). For every role, the expected
 * access per record is checked twice: with UserRecordAccess (Read/Edit as Salesforce
 * computes it) and with a System.runAs USER_MODE query (what the user can actually see).
 *
 *              Workspace  Project  Work Item  Activity Log
 *   Owner      Edit       Edit     Edit       Read
 *   Admin      Edit       Edit     Edit       Read
 *   Member     Read       Read     Edit       Read
 *   Viewer     Read       Read     Read       Read
 *   Non-member None       None     None       None
 */
@IsTest
private class SharingMatrixTest {
  private static final List<String> OBJECTS = new List<String>{
    'Workspace__c',
    'Project__c',
    'Work_Item__c',
    'Activity_Log__c'
  };
  private static final List<String> NONE = new List<String>{
    'None',
    'None',
    'None',
    'None'
  };

  @TestSetup
  static void setup() {
    User ownerA = PmimpTestData.createUser('OwnerA', PmimpTestData.CREATOR);
    User ownerB = PmimpTestData.createUser('OwnerB', PmimpTestData.CREATOR);
    Map<String, User> membersA = new Map<String, User>{
      'Admin' => PmimpTestData.createUser('AdminA', PmimpTestData.USER),
      'Member' => PmimpTestData.createUser('MemberA', PmimpTestData.USER),
      'Viewer' => PmimpTestData.createUser('ViewerA', PmimpTestData.USER)
    };
    Workspace__c a = PmimpTestData.createWorkspace(ownerA, 'A');
    Workspace__c b = PmimpTestData.createWorkspace(ownerB, 'B');

    List<MembershipService.NewMember> requests = new List<MembershipService.NewMember>();
    for (String role : membersA.keySet()) {
      requests.add(
        new MembershipService.NewMember(a.Id, membersA.get(role).Id, role)
      );
    }
    List<Workspace_Member__c> added;
    System.runAs(ownerA) {
      added = MembershipService.instance.addMembers(requests);
    }
    PmimpTestData.syncMemberGroups(
      new Map<Id, Workspace_Member__c>(added).keySet()
    );

    List<Work_Item__c> items = new List<Work_Item__c>{
      projectWithItem(ownerA, a, 'AAA'),
      projectWithItem(ownerB, b, 'BBB')
    };

    // Activity logs are written by the event subscriber (task 4.2), which shares them
    // through the same SharingService call.
    List<Activity_Log__c> logs = new List<Activity_Log__c>();
    for (Work_Item__c item : items) {
      logs.add(
        new Activity_Log__c(
          Workspace__c = item.Workspace__c,
          Work_Item__c = item.Id,
          Action__c = 'Created'
        )
      );
    }
    Database.insert(logs, System.AccessLevel.SYSTEM_MODE);
    SharingService.instance.shareWithWorkspaceGroups(
      logs,
      SharingService.ACTIVITY_LOG_ACCESS
    );
  }

  // A project and a work item created by the workspace owner (user mode).
  private static Work_Item__c projectWithItem(
    User owner,
    Workspace__c ws,
    String prefix
  ) {
    Work_Item__c item;
    System.runAs(owner) {
      Project__c project = new Project__c(
        Name = 'Project ' + prefix,
        Workspace__c = ws.Id,
        Key_Prefix__c = prefix
      );
      insert project;
      item = new Work_Item__c(
        Name = prefix + '-1',
        Title__c = 'First item',
        Project__c = project.Id
      );
      insert item;
    }
    return [
      SELECT Id, Workspace__c
      FROM Work_Item__c
      WHERE Id = :item.Id
      WITH SYSTEM_MODE
    ];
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

  // Record IDs of a workspace in OBJECTS order.
  private static List<Id> recordsOf(String workspaceName) {
    Workspace__c ws = [
      SELECT Id
      FROM Workspace__c
      WHERE Name = :workspaceName
      WITH SYSTEM_MODE
    ];
    Work_Item__c item = [
      SELECT Id, Project__c
      FROM Work_Item__c
      WHERE Workspace__c = :ws.Id
      WITH SYSTEM_MODE
    ];
    // The row this test made (rows from the activity log have a Unique_Key__c).
    Activity_Log__c log = [
      SELECT Id
      FROM Activity_Log__c
      WHERE Workspace__c = :ws.Id AND Unique_Key__c = NULL
      WITH SYSTEM_MODE
    ];
    return new List<Id>{ ws.Id, item.Project__c, item.Id, log.Id };
  }

  // Access of a user to a workspace's records, in OBJECTS order ('Edit', 'Read' or 'None')
  // as Salesforce computes it (UserRecordAccess); cross-checked against what a runAs
  // USER_MODE query returns.
  private static List<String> accessOf(String lastName, String workspaceName) {
    User u = user(lastName);
    List<Id> recordIds = recordsOf(workspaceName);
    Map<Id, UserRecordAccess> accessById = new Map<Id, UserRecordAccess>();
    for (UserRecordAccess access : [
      SELECT RecordId, HasReadAccess, HasEditAccess
      FROM UserRecordAccess
      WHERE UserId = :u.Id AND RecordId IN :recordIds
    ]) {
      accessById.put(access.RecordId, access);
    }
    List<Boolean> visible = visibleTo(u, recordIds);
    List<String> levels = new List<String>();
    for (Integer i = 0; i < OBJECTS.size(); i++) {
      UserRecordAccess access = accessById.get(recordIds[i]);
      String level = access.HasEditAccess
        ? 'Edit'
        : (access.HasReadAccess ? 'Read' : 'None');
      Assert.areEqual(
        level != 'None',
        visible[i],
        lastName + ' on ' + workspaceName + '.' + OBJECTS[i] + ' (runAs query)'
      );
      levels.add(level);
    }
    return levels;
  }

  // Whether each record is returned by a USER_MODE query run as the user: one query per
  // object on purpose (four objects).
  @SuppressWarnings('PMD.OperationWithLimitsInLoop')
  private static List<Boolean> visibleTo(User u, List<Id> recordIds) {
    List<Boolean> visible = new List<Boolean>();
    System.runAs(u) {
      for (Integer i = 0; i < OBJECTS.size(); i++) {
        visible.add(
          Database.countQueryWithBinds(
            'SELECT COUNT() FROM ' + OBJECTS[i] + ' WHERE Id = :recordId',
            new Map<String, Object>{ 'recordId' => recordIds[i] },
            System.AccessLevel.USER_MODE
          ) == 1
        );
      }
    }
    return visible;
  }

  // Salesforce reports a refused write as either access status code.
  private static void assertAccessDenied(DmlException e) {
    Set<System.StatusCode> denied = new Set<System.StatusCode>{
      System.StatusCode.INSUFFICIENT_ACCESS_OR_READONLY,
      System.StatusCode.INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY
    };
    Assert.isTrue(
      denied.contains(e.getDmlType(0)),
      String.valueOf(e.getDmlType(0))
    );
  }

  // ---- The matrix ------------------------------------------------------------

  @IsTest
  static void owner() {
    Assert.areEqual(
      new List<String>{ 'Edit', 'Edit', 'Edit', 'Read' },
      accessOf('OwnerA', 'A'),
      'OwnerA on A'
    );
    Assert.areEqual(NONE, accessOf('OwnerA', 'B'), 'OwnerA on B');
  }

  @IsTest
  static void admin() {
    Assert.areEqual(
      new List<String>{ 'Edit', 'Edit', 'Edit', 'Read' },
      accessOf('AdminA', 'A'),
      'AdminA on A'
    );
    Assert.areEqual(NONE, accessOf('AdminA', 'B'), 'AdminA on B');
  }

  @IsTest
  static void member() {
    Assert.areEqual(
      new List<String>{ 'Read', 'Read', 'Edit', 'Read' },
      accessOf('MemberA', 'A'),
      'MemberA on A'
    );
    Assert.areEqual(NONE, accessOf('MemberA', 'B'), 'MemberA on B');
  }

  @IsTest
  static void viewer() {
    Assert.areEqual(
      new List<String>{ 'Read', 'Read', 'Read', 'Read' },
      accessOf('ViewerA', 'A'),
      'ViewerA on A'
    );
    Assert.areEqual(NONE, accessOf('ViewerA', 'B'), 'ViewerA on B');
  }

  @IsTest
  static void nonMember() {
    // OwnerB owns workspace B but is not a member of A.
    Assert.areEqual(NONE, accessOf('OwnerB', 'A'), 'OwnerB on A');
    Assert.areEqual(
      new List<String>{ 'Edit', 'Edit', 'Edit', 'Read' },
      accessOf('OwnerB', 'B'),
      'OwnerB on B'
    );
  }

  // ---- Access follows membership ---------------------------------------------

  @IsTest
  static void removedMemberLosesAllAccess() {
    Id workspaceId = recordsOf('A')[0];
    Id memberUserId = user('MemberA').Id;
    Workspace_Member__c member = [
      SELECT Id
      FROM Workspace_Member__c
      WHERE Workspace__c = :workspaceId AND User__c = :memberUserId
      WITH SYSTEM_MODE
    ];
    System.runAs(user('OwnerA')) {
      MembershipService.instance.removeMembers(new Set<Id>{ member.Id });
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ member.Id });
    Assert.areEqual(NONE, accessOf('MemberA', 'A'), 'MemberA on A');
  }

  @IsTest
  static void roleChangeChangesAccess() {
    Id workspaceId = recordsOf('A')[0];
    Id viewerUserId = user('ViewerA').Id;
    Workspace_Member__c member = [
      SELECT Id
      FROM Workspace_Member__c
      WHERE Workspace__c = :workspaceId AND User__c = :viewerUserId
      WITH SYSTEM_MODE
    ];
    System.runAs(user('OwnerA')) {
      MembershipService.instance.changeRoles(
        new Map<Id, String>{ member.Id => 'Admin' }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ member.Id });
    Assert.areEqual(
      new List<String>{ 'Edit', 'Edit', 'Edit', 'Read' },
      accessOf('ViewerA', 'A'),
      'ViewerA on A'
    );
  }

  // ---- Writes are refused, not only hidden -------------------------------------

  @IsTest
  static void viewerCannotEditTheWorkItem() {
    Id itemId = recordsOf('A')[2];
    System.runAs(user('ViewerA')) {
      try {
        update new Work_Item__c(Id = itemId, Title__c = 'Changed by a viewer');
        Assert.fail('a Viewer must not edit work items');
      } catch (DmlException e) {
        assertAccessDenied(e);
      }
    }
  }

  @IsTest
  static void memberCanEditTheWorkItemButNotTheProject() {
    List<Id> records = recordsOf('A');
    System.runAs(user('MemberA')) {
      update new Work_Item__c(
        Id = records[2],
        Title__c = 'Changed by a member'
      );
      try {
        update new Project__c(
          Id = records[1],
          Description__c = 'Changed by a member'
        );
        Assert.fail('a Member must not edit projects');
      } catch (DmlException e) {
        assertAccessDenied(e);
      }
    }
    Assert.areEqual(
      'Changed by a member',
      [
        SELECT Title__c
        FROM Work_Item__c
        WHERE Id = :records[2]
        WITH SYSTEM_MODE
      ]
      .Title__c
    );
  }

  @IsTest
  static void nonMemberCannotEditAnything() {
    List<Id> records = recordsOf('A');
    System.runAs(user('OwnerB')) {
      List<Database.SaveResult> results = Database.update(
        new List<SObject>{
          new Workspace__c(Id = records[0], Description__c = 'x'),
          new Project__c(Id = records[1], Description__c = 'x'),
          new Work_Item__c(Id = records[2], Title__c = 'x')
        },
        false
      );
      for (Database.SaveResult result : results) {
        Assert.isFalse(result.isSuccess(), String.valueOf(result));
      }
    }
  }
}
