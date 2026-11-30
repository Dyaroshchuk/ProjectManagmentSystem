/**
 * WorkflowService: template copy, read, save with the version lock, template switch,
 * status remapping (in the request and in StatusRemapBatch) and category resync.
 * Project P (Simple template) has items TODO, TODO, IN_PROGRESS, DONE.
 */
@IsTest
private class WorkflowServiceTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('WfsOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('WfsMember', PmimpTestData.USER);
    PmimpTestData.createUser('WfsOutsider', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Workflow Service');
    List<Workspace_Member__c> added;
    System.runAs(owner) {
      added = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member')
        }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ added[0].Id });
    Project__c project = PmimpTestData.createProject(owner, ws.Id, 'WF');
    PmimpTestData.createItems(
      owner,
      project,
      new List<String>{ 'TODO', 'TODO', 'IN_PROGRESS', 'DONE' }
    );
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Project__c project(String prefix) {
    return [
      SELECT Id, Workspace__c, Key_Prefix__c
      FROM Project__c
      WHERE Key_Prefix__c = :prefix
      WITH SYSTEM_MODE
    ];
  }

  // A project created with an explicit template (the default comes from PmimpTestData).
  private static Project__c projectWithTemplate(
    String prefix,
    String templateKey
  ) {
    ProjectService.NewProject request = new ProjectService.NewProject();
    request.workspaceId = project('WF').Workspace__c;
    request.name = 'Project ' + prefix;
    request.keyPrefix = prefix;
    request.templateKey = templateKey;
    Project__c project;
    System.runAs(user('WfsOwner')) {
      project = ProjectService.instance.createProjects(
        new List<ProjectService.NewProject>{ request }
      )[0];
    }
    return project;
  }

  private static WorkflowDto load() {
    WorkflowDto dto;
    System.runAs(user('WfsOwner')) {
      dto = WorkflowService.instance.getWorkflow(project('WF').Id);
    }
    return dto;
  }

  private static WorkflowService.SaveRequest request(
    WorkflowDefinition definition,
    String templateKey
  ) {
    WorkflowService.SaveRequest request = new WorkflowService.SaveRequest();
    request.projectId = project('WF').Id;
    request.version = 1;
    request.definition = definition;
    request.templateKey = templateKey;
    return request;
  }

  private static WorkflowDto save(
    String lastName,
    WorkflowService.SaveRequest request
  ) {
    WorkflowDto dto;
    System.runAs(user(lastName)) {
      dto = WorkflowService.instance.saveWorkflow(request);
    }
    return dto;
  }

  private static PmimpException saveFails(
    String lastName,
    WorkflowService.SaveRequest request
  ) {
    try {
      save(lastName, request);
    } catch (PmimpException e) {
      return e;
    }
    Assert.fail('expected the save to fail');
    return null;
  }

  // Status key => category per item, sorted by item name.
  private static List<String> itemStatuses() {
    List<String> result = new List<String>();
    for (Work_Item__c item : [
      SELECT Status_Key__c, Status_Category__c
      FROM Work_Item__c
      WHERE Project__r.Key_Prefix__c = 'WF'
      WITH SYSTEM_MODE
      ORDER BY Name
    ]) {
      result.add(item.Status_Key__c + '/' + item.Status_Category__c);
    }
    return result;
  }

  private static WorkflowService.SaveRequest switchToContent() {
    WorkflowService.SaveRequest request = request(null, 'Content');
    request.statusMapping = new Map<String, String>{
      'TODO' => 'IDEA',
      'IN_PROGRESS' => 'DRAFTING',
      'DONE' => 'PUBLISHED'
    };
    return request;
  }

  @IsTest
  static void newProjectsCopyTheDefaultOrTheChosenTemplate() {
    WorkflowDto simple = load();
    Assert.areEqual(
      'Simple',
      simple.templateKey,
      'blank = the default template'
    );
    Assert.areEqual(1, simple.version);
    Assert.areEqual('TODO', simple.definition.getDefaultStatus());

    Project__c software = projectWithTemplate('SW', 'Software');
    WorkflowDto dto;
    System.runAs(user('WfsOwner')) {
      dto = WorkflowService.instance.getWorkflow(software.Id);
    }
    Assert.areEqual('Software', dto.templateKey);
    Assert.areEqual('BACKLOG', dto.definition.getDefaultStatus());
  }

  @IsTest
  static void anUnknownTemplateIsRejected() {
    try {
      projectWithTemplate('XX', 'Kanban');
      Assert.fail('unknown template');
    } catch (PmimpException e) {
      Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
      Assert.isTrue(e.getMessage().contains('Kanban'), e.getMessage());
    }
  }

  @IsTest
  static void membersCanReadOutsidersCannot() {
    // Looked up first: SYSTEM_MODE skips permissions, not sharing.
    Id projectId = project('WF').Id;
    System.runAs(user('WfsMember')) {
      Assert.areEqual(
        'Simple',
        WorkflowService.instance.getWorkflow(projectId).templateKey
      );
    }
    System.runAs(user('WfsOutsider')) {
      try {
        WorkflowService.instance.getWorkflow(projectId);
        Assert.fail('outsiders must not see the workflow');
      } catch (NotFoundException e) {
        Assert.areEqual(ErrorCodes.NOT_FOUND, e.getCode());
      }
    }
  }

  @IsTest
  static void ownerSavesADefinitionAndTheVersionMovesOn() {
    WorkflowDefinition definition = load().definition;
    definition.getStatus('IN_PROGRESS').label = 'Doing';
    WorkflowDto saved = save('WfsOwner', request(definition, null));
    Assert.areEqual(2, saved.version);
    Assert.areEqual('Doing', saved.definition.getStatus('IN_PROGRESS').label);
    Assert.areEqual('Simple', saved.templateKey, 'an edit keeps the origin');
    Assert.isFalse(saved.remapInProgress);
  }

  @IsTest
  static void aStaleVersionIsAConflict() {
    save('WfsOwner', request(load().definition, null)); // now version 2
    PmimpException e = saveFails('WfsOwner', request(load().definition, null));
    Assert.areEqual(ErrorCodes.CONFLICT, e.getCode());
    Assert.areEqual(2, e.getDetails().get('currentVersion'));
  }

  @IsTest
  static void onlyOwnersAndAdminsMaySave() {
    PmimpException e = saveFails('WfsMember', request(load().definition, null));
    Assert.areEqual(ErrorCodes.FORBIDDEN, e.getCode());
    e = saveFails('WfsOutsider', request(load().definition, null));
    Assert.areEqual(ErrorCodes.NOT_FOUND, e.getCode());
  }

  @IsTest
  static void aRequestNeedsExactlyOneOfDefinitionAndTemplate() {
    for (
      WorkflowService.SaveRequest bad : new List<WorkflowService.SaveRequest>{
        request(null, null),
        request(load().definition, 'Software'),
        null
      }
    ) {
      PmimpException e = saveFails('WfsOwner', bad);
      Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
      Assert.areEqual(
        Label.PMIMP_Error_Workflow_Request_Invalid,
        e.getMessage()
      );
    }
    WorkflowService.SaveRequest noVersion = request(null, 'Software');
    noVersion.version = null;
    Assert.areEqual(
      ErrorCodes.VALIDATION,
      saveFails('WfsOwner', noVersion).getCode()
    );
  }

  @IsTest
  static void anInvalidDefinitionReturnsEveryProblem() {
    WorkflowDefinition definition = load().definition;
    definition.defaultStatus = 'DONE';
    definition.getStatus('TODO').label = '';
    PmimpException e = saveFails('WfsOwner', request(definition, null));
    Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
    Assert.areEqual(2, ((List<String>) e.getDetails().get('errors')).size());
    Assert.areEqual(1, load().version, 'nothing saved');
  }

  @IsTest
  static void switchingTemplateKeepsItemsOnSharedStatuses() {
    WorkflowDto saved = save('WfsOwner', request(null, 'Software'));
    Assert.areEqual('Software', saved.templateKey);
    Assert.areEqual(2, saved.version);
    Assert.areEqual(
      new List<String>{
        'TODO/NOT_STARTED',
        'TODO/NOT_STARTED',
        'IN_PROGRESS/IN_PROGRESS',
        'DONE/DONE'
      },
      itemStatuses(),
      'Software has TODO, IN_PROGRESS and DONE too'
    );
  }

  @IsTest
  static void removingStatusesInUseNeedsAMapping() {
    PmimpException e = saveFails('WfsOwner', request(null, 'Content'));
    Assert.areEqual(ErrorCodes.STATUS_IN_USE, e.getCode());
    Assert.areEqual('statusMapping', e.getField());
    Assert.areEqual(
      new Map<String, Integer>{ 'TODO' => 2, 'IN_PROGRESS' => 1, 'DONE' => 1 },
      e.getDetails().get('statuses')
    );
    Assert.areEqual('Simple', load().templateKey, 'nothing saved');
  }

  @IsTest
  static void aMappingMovesItemsInTheRequest() {
    WorkflowDto saved = save('WfsOwner', switchToContent());
    Assert.areEqual('Content', saved.templateKey);
    Assert.isFalse(saved.remapInProgress);
    Assert.areEqual(
      new List<String>{
        'IDEA/NOT_STARTED',
        'IDEA/NOT_STARTED',
        'DRAFTING/IN_PROGRESS',
        'PUBLISHED/DONE'
      },
      itemStatuses()
    );
  }

  @IsTest
  static void aMappingMustTargetANewStatus() {
    WorkflowService.SaveRequest request = switchToContent();
    request.statusMapping.put('DONE', 'SHIPPED');
    PmimpException e = saveFails('WfsOwner', request);
    Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
    Assert.isTrue(e.getMessage().contains('SHIPPED'), e.getMessage());
  }

  @IsTest
  static void removingAnUnusedStatusNeedsNoMapping() {
    WorkflowDefinition definition = load().definition;
    WorkflowDefinition.Status review = new WorkflowDefinition.Status();
    review.key = 'REVIEW';
    review.label = 'Review';
    review.category = WorkflowDefinition.IN_PROGRESS;
    definition.statuses.add(review);
    save('WfsOwner', request(definition, null)); // version 2

    definition.statuses.remove(definition.statuses.size() - 1);
    WorkflowService.SaveRequest request = request(definition, null);
    request.version = 2;
    Assert.areEqual(3, save('WfsOwner', request).version);
  }

  @IsTest
  static void aCategoryChangeResyncsItems() {
    WorkflowDefinition definition = load().definition;
    definition.getStatus('IN_PROGRESS')
      .category = WorkflowDefinition.NOT_STARTED;
    save('WfsOwner', request(definition, null));
    Assert.areEqual('IN_PROGRESS/NOT_STARTED', itemStatuses()[2]);
  }

  @IsTest
  static void manyAffectedItemsMoveInABatch() {
    WorkflowService.syncRemapLimit = 2;
    WorkflowDto saved;
    Test.startTest();
    saved = save('WfsOwner', switchToContent());
    Assert.isTrue(saved.remapInProgress);
    Assert.areEqual('TODO/NOT_STARTED', itemStatuses()[0], 'not moved yet');
    Test.stopTest();
    Assert.areEqual(
      new List<String>{
        'IDEA/NOT_STARTED',
        'IDEA/NOT_STARTED',
        'DRAFTING/IN_PROGRESS',
        'PUBLISHED/DONE'
      },
      itemStatuses()
    );
  }

  @IsTest
  static void theBatchLogsRowsItCannotSave() {
    Work_Item__c item = [
      SELECT Id, Status_Key__c
      FROM Work_Item__c
      WHERE Status_Key__c = 'DONE'
      WITH SYSTEM_MODE
    ];
    // Items are never deleted except with the bypass (what an admin's bypass does).
    BypassService.bypass('WorkItemTriggerHandler');
    Database.delete(item, System.AccessLevel.SYSTEM_MODE);
    BypassService.clearBypass('WorkItemTriggerHandler');
    StatusRemapBatch job = new StatusRemapBatch(
      project('WF').Id,
      new Map<String, String>{ 'DONE' => 'PUBLISHED' },
      new Set<String>{ 'DONE' }
    );
    job.execute(null, new List<Work_Item__c>{ item });
    job.finish(null);
    Test.getEventBus().deliver();
    Log__c log = [
      SELECT Type__c, Record_Id__c
      FROM Log__c
      WHERE Source__c = 'StatusRemapBatch.execute'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(Logger.TYPE_ERROR, log.Type__c);
    Assert.areEqual(String.valueOf(item.Id), log.Record_Id__c);
  }
}
