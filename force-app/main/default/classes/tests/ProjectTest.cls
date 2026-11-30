/**
 * Project trigger (prefix format, uniqueness per workspace, immutability, workflow on
 * insert) and ProjectService (template choice, role check).
 */
@IsTest
private class ProjectTest {
  private static final Map<String, Id> WORKSPACE_IDS = new Map<String, Id>();

  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('PrjOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('PrjMember', PmimpTestData.USER);
    Workspace__c one = PmimpTestData.createWorkspace(owner, 'Projects One');
    PmimpTestData.createWorkspace(owner, 'Projects Two');
    List<Workspace_Member__c> added;
    System.runAs(owner) {
      added = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(one.Id, member.Id, 'Member')
        }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ added[0].Id });
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id workspace(String name) {
    if (!WORKSPACE_IDS.containsKey(name)) {
      WORKSPACE_IDS.put(
        name,
        [SELECT Id FROM Workspace__c WHERE Name = :name WITH SYSTEM_MODE].Id
      );
    }
    return WORKSPACE_IDS.get(name);
  }

  private static Project__c newProject(String workspaceName, String prefix) {
    return new Project__c(
      Name = 'Project ' + prefix,
      Workspace__c = workspace(workspaceName),
      Key_Prefix__c = prefix
    );
  }

  // Inserts as the owner; returns the first error message, or null on success.
  private static String insertError(List<Project__c> projects) {
    try {
      System.runAs(user('PrjOwner')) {
        insert projects;
      }
      return null;
    } catch (DmlException e) {
      return e.getDmlMessage(0);
    }
  }

  private static ProjectService.NewProject request(
    String prefix,
    String templateKey
  ) {
    ProjectService.NewProject request = new ProjectService.NewProject();
    request.workspaceId = workspace('Projects One');
    request.name = 'Project ' + prefix;
    request.keyPrefix = prefix;
    request.templateKey = templateKey;
    return request;
  }

  private static Workflow__c workflowOf(Id projectId) {
    return [
      SELECT Template_Key__c, Version__c
      FROM Workflow__c
      WHERE Project__c = :projectId
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void aNewProjectGetsANormalizedPrefixAndTheDefaultWorkflow() {
    Project__c project = newProject('Projects One', '  prj ');
    Assert.isNull(insertError(new List<Project__c>{ project }));
    Project__c saved = [
      SELECT Key_Prefix__c, Prefix_Unique_Key__c, Workspace__c
      FROM Project__c
      WHERE Id = :project.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('PRJ', saved.Key_Prefix__c);
    Assert.areEqual(saved.Workspace__c + ':PRJ', saved.Prefix_Unique_Key__c);
    Workflow__c workflow = workflowOf(project.Id);
    Assert.areEqual('Simple', workflow.Template_Key__c);
    Assert.areEqual(1, workflow.Version__c);
  }

  @IsTest
  static void prefixesMustMatchTheFormat() {
    for (String bad : new List<String>{ 'P', '1AB', 'AB-C', 'AB C', 'A_B' }) {
      String error = insertError(
        new List<Project__c>{ newProject('Projects One', bad) }
      );
      Assert.isNotNull(error, bad + ' must be rejected');
      Assert.isTrue(error.startsWith('[VALIDATION] '), error);
    }
    Assert.isTrue(
      insertError(new List<Project__c>{ newProject('Projects One', null) })
        .startsWith('[VALIDATION] '),
      'a prefix is required'
    );
    Assert.isNull(
      insertError(
        new List<Project__c>{
          newProject('Projects One', 'AB'),
          newProject('Projects One', 'A123456789')
        }
      ),
      '2 and 10 characters'
    );
  }

  @IsTest
  static void aPrefixIsUniqueInItsWorkspace() {
    Assert.isNull(
      insertError(new List<Project__c>{ newProject('Projects One', 'WEB') })
    );
    String taken = String.format(
      Label.PMIMP_Error_Prefix_Taken,
      new List<Object>{ 'WEB' }
    );
    Assert.areEqual(
      '[VALIDATION] ' + taken,
      insertError(new List<Project__c>{ newProject('Projects One', 'web') }),
      'already used, whatever the case'
    );
    Assert.isTrue(
      insertError(
          new List<Project__c>{
            newProject('Projects One', 'APP'),
            newProject('Projects One', 'APP')
          }
        )
        .contains(taken.replace('WEB', 'APP')),
      'twice in one insert'
    );
    Assert.isNull(
      insertError(new List<Project__c>{ newProject('Projects Two', 'WEB') }),
      'other workspaces may use it'
    );
  }

  @IsTest
  static void thePrefixNeverChanges() {
    Project__c project = newProject('Projects One', 'OLD');
    insertError(new List<Project__c>{ project });
    System.runAs(user('PrjOwner')) {
      try {
        update new Project__c(Id = project.Id, Key_Prefix__c = 'NEW');
        Assert.fail('the prefix must not change');
      } catch (DmlException e) {
        Assert.areEqual(
          '[VALIDATION] ' + Label.PMIMP_Error_Prefix_Immutable,
          e.getDmlMessage(0)
        );
      }
      update new Project__c(
        Id = project.Id,
        Name = 'Renamed',
        Key_Prefix__c = ' old'
      );
    }
    Project__c saved = [
      SELECT Name, Key_Prefix__c
      FROM Project__c
      WHERE Id = :project.Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Renamed', saved.Name, 'other fields can change');
    Assert.areEqual('OLD', saved.Key_Prefix__c);
  }

  @IsTest
  static void theServiceCopiesTheChosenTemplate() {
    List<Project__c> projects;
    System.runAs(user('PrjOwner')) {
      projects = ProjectService.instance.createProjects(
        new List<ProjectService.NewProject>{
          request('SW', 'Software'),
          request('CNT', 'Content'),
          request('DEF', null)
        }
      );
    }
    Assert.areEqual('Software', workflowOf(projects[0].Id).Template_Key__c);
    Assert.areEqual('Content', workflowOf(projects[1].Id).Template_Key__c);
    Assert.areEqual('Simple', workflowOf(projects[2].Id).Template_Key__c);
  }

  @IsTest
  static void anUnknownTemplateRollsTheProjectBack() {
    System.runAs(user('PrjOwner')) {
      try {
        ProjectService.instance.createProjects(
          new List<ProjectService.NewProject>{ request('KAN', 'Kanban') }
        );
        Assert.fail('unknown template');
      } catch (PmimpException e) {
        Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
        Assert.isTrue(e.getMessage().contains('Kanban'), e.getMessage());
      }
    }
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Project__c
        WHERE Key_Prefix__c = 'KAN'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void serviceErrorsUseTheErrorContract() {
    insertError(new List<Project__c>{ newProject('Projects One', 'DUP') });
    System.runAs(user('PrjOwner')) {
      try {
        ProjectService.instance.createProjects(
          new List<ProjectService.NewProject>{ request('dup', null) }
        );
        Assert.fail('prefix taken');
      } catch (PmimpException e) {
        Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
      }
      Assert.isTrue(
        ProjectService.instance.createProjects(null).isEmpty(),
        'nothing to do'
      );
    }
  }

  @IsTest
  static void onlyOwnersAndAdminsCreateProjects() {
    System.runAs(user('PrjMember')) {
      try {
        ProjectService.instance.createProjects(
          new List<ProjectService.NewProject>{ request('MEM', null) }
        );
        Assert.fail('members must not create projects');
      } catch (ForbiddenException e) {
        Assert.areEqual(ErrorCodes.FORBIDDEN, e.getCode());
      }
    }
  }

  @IsTest
  static void twoHundredProjectsInOneInsert() {
    List<Project__c> projects = new List<Project__c>();
    for (Integer i = 0; i < 200; i++) {
      projects.add(newProject('Projects One', 'BULK' + i));
    }
    Test.startTest();
    Assert.isNull(insertError(projects));
    Test.stopTest();
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Workflow__c
        WHERE Project__r.Key_Prefix__c LIKE 'BULK%'
        WITH SYSTEM_MODE
      ]
    );
  }
}
