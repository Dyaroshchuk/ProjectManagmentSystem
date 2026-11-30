/**
 * Invariants of Workflow__c (valid definition, version bump, one per project) and the
 * category sync they drive on Work_Item__c, whatever saves the records.
 */
@IsTest
private class WorkflowTriggerTest {
  private static final String SIMPLE =
    '{"schemaVersion":1,"defaultStatus":"TODO","statuses":[' +
    '{"key":"TODO","label":"To Do","category":"NOT_STARTED","order":1},' +
    '{"key":"DOING","label":"Doing","category":"IN_PROGRESS","order":2},' +
    '{"key":"DONE","label":"Done","category":"DONE","order":3}]}';

  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('WfOwner', PmimpTestData.CREATOR);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Workflow WS');
    // Without the Project trigger, so the project has no workflow yet.
    BypassService.bypass('ProjectTriggerHandler');
    System.runAs(owner) {
      insert new Project__c(
        Name = 'Bare',
        Workspace__c = ws.Id,
        Key_Prefix__c = 'BARE'
      );
    }
  }

  private static User owner() {
    return [SELECT Id FROM User WHERE LastName = 'WfOwner' WITH SYSTEM_MODE];
  }

  private static Project__c project() {
    return [
      SELECT Id, Key_Prefix__c
      FROM Project__c
      WHERE Key_Prefix__c = 'BARE'
      WITH SYSTEM_MODE
    ];
  }

  private static Workflow__c insertWorkflow(String definition) {
    Workflow__c workflow = new Workflow__c(
      Project__c = project().Id,
      Definition__c = definition
    );
    System.runAs(owner()) {
      insert workflow;
    }
    return reload(workflow.Id);
  }

  private static Workflow__c reload(Id workflowId) {
    return [
      SELECT Version__c, Schema_Version__c, Unique_Key__c, Definition__c
      FROM Workflow__c
      WHERE Id = :workflowId
      WITH SYSTEM_MODE
    ];
  }

  private static void assertValidationError(DmlException e, String message) {
    String text = e.getDmlMessage(0);
    Assert.isTrue(text.startsWith('[VALIDATION] '), text);
    Assert.isTrue(text.contains(message), text);
  }

  @IsTest
  static void newWorkflowStartsAtVersionOne() {
    Workflow__c workflow = insertWorkflow(SIMPLE);
    Assert.areEqual(1, workflow.Version__c);
    Assert.areEqual(1, workflow.Schema_Version__c);
    Assert.areEqual(String.valueOf(project().Id), workflow.Unique_Key__c);
  }

  @IsTest
  static void invalidJsonIsRejected() {
    try {
      insertWorkflow('{"statuses": [');
      Assert.fail('invalid JSON must be rejected');
    } catch (DmlException e) {
      assertValidationError(e, Label.PMIMP_Error_Workflow_Invalid_Json);
    }
  }

  @IsTest
  static void invalidDefinitionListsEveryProblem() {
    String definition = SIMPLE.replace(
        '"defaultStatus":"TODO"',
        '"defaultStatus":"DONE"'
      )
      .replace('"label":"Doing"', '"label":""');
    try {
      insertWorkflow(definition);
      Assert.fail('invalid definition must be rejected');
    } catch (DmlException e) {
      assertValidationError(
        e,
        String.format(
          Label.PMIMP_Error_Workflow_Label_Required,
          new List<Object>{ 'DOING' }
        )
      );
      assertValidationError(
        e,
        String.format(
          Label.PMIMP_Error_Workflow_Default_Done,
          new List<Object>{ 'DONE' }
        )
      );
    }
  }

  @IsTest
  static void aProjectHasOneWorkflow() {
    insertWorkflow(SIMPLE);
    try {
      insertWorkflow(SIMPLE);
      Assert.fail('a second workflow must be rejected');
    } catch (DmlException e) {
      Assert.areEqual(StatusCode.DUPLICATE_VALUE, e.getDmlType(0));
    }
  }

  @IsTest
  static void definitionChangeBumpsTheVersion() {
    Workflow__c workflow = insertWorkflow(SIMPLE);
    System.runAs(owner()) {
      update new Workflow__c(
        Id = workflow.Id,
        Definition__c = SIMPLE.replace('"Doing"', '"Working"')
      );
      update new Workflow__c(
        Id = workflow.Id,
        Definition__c = SIMPLE.replace('"Doing"', '"Busy"')
      );
    }
    Assert.areEqual(3, reload(workflow.Id).Version__c);
  }

  @IsTest
  static void versionOnlyMovesWithTheDefinition() {
    Workflow__c workflow = insertWorkflow(SIMPLE);
    // System mode: no user can edit Version__c (read-only field). Explicit, because
    // plain DML runs in user mode on API 67.
    Database.update(
      new Workflow__c(
        Id = workflow.Id,
        Version__c = 42,
        Template_Key__c = 'Custom'
      ),
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.areEqual(1, reload(workflow.Id).Version__c);
  }

  @IsTest
  static void invalidUpdateIsRejectedAndKeepsTheOldDefinition() {
    Workflow__c workflow = insertWorkflow(SIMPLE);
    try {
      System.runAs(owner()) {
        update new Workflow__c(
          Id = workflow.Id,
          Definition__c = SIMPLE.replace(
            '"category":"DONE"',
            '"category":"FINISHED"'
          )
        );
      }
      Assert.fail('invalid definition must be rejected');
    } catch (DmlException e) {
      assertValidationError(e, 'FINISHED');
    }
    Workflow__c saved = reload(workflow.Id);
    Assert.areEqual(SIMPLE, saved.Definition__c);
    Assert.areEqual(1, saved.Version__c);
  }

  @IsTest
  static void itemsTakeTheirCategoryFromTheWorkflow() {
    insertWorkflow(SIMPLE);
    List<Work_Item__c> items = PmimpTestData.createItems(
      owner(),
      project(),
      new List<String>{ 'TODO', 'DOING', 'DONE', 'UNKNOWN' }
    );
    Map<Id, Work_Item__c> saved = new Map<Id, Work_Item__c>(
      [
        SELECT Status_Category__c
        FROM Work_Item__c
        WHERE Id IN :items
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual('NOT_STARTED', saved.get(items[0].Id).Status_Category__c);
    Assert.areEqual('IN_PROGRESS', saved.get(items[1].Id).Status_Category__c);
    Assert.areEqual('DONE', saved.get(items[2].Id).Status_Category__c);
    Assert.isNull(saved.get(items[3].Id).Status_Category__c, 'unknown key');
  }

  @IsTest
  static void aWorkflowChangeReachesItemsSavedInTheSameTransaction() {
    Workflow__c workflow = insertWorkflow(SIMPLE);
    Work_Item__c item = PmimpTestData.createItems(
      owner(),
      project(),
      new List<String>{ 'DOING' }
    )[0];
    System.runAs(owner()) {
      update new Workflow__c(
        Id = workflow.Id,
        Definition__c = SIMPLE.replace(
          '"category":"IN_PROGRESS"',
          '"category":"NOT_STARTED"'
        )
      );
      update new Work_Item__c(Id = item.Id, Status_Key__c = 'DOING');
    }
    Assert.areEqual(
      'NOT_STARTED',
      [
        SELECT Status_Category__c
        FROM Work_Item__c
        WHERE Id = :item.Id
        WITH SYSTEM_MODE
      ]
      .Status_Category__c,
      'the cached definition was dropped'
    );
  }

  @IsTest
  static void anUnreadableStoredDefinitionIsSkippedAndLogged() {
    BypassService.bypass('WorkflowTriggerHandler');
    Workflow__c workflow = new Workflow__c(
      Project__c = project().Id,
      Definition__c = 'not json'
    );
    Database.insert(workflow, System.AccessLevel.SYSTEM_MODE);
    BypassService.clearBypass('WorkflowTriggerHandler');

    Map<Id, WorkflowDefinition> definitions = WorkflowDefinitions.forProjects(
      new Set<Id>{ project().Id }
    );
    Assert.isTrue(definitions.isEmpty(), 'unreadable definitions are skipped');
    Test.getEventBus().deliver();
    Log__c log = [
      SELECT Type__c, Record_Id__c
      FROM Log__c
      WHERE Source__c = 'WorkflowDefinitions.load'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(Logger.TYPE_WARN, log.Type__c);
    Assert.areEqual(String.valueOf(workflow.Id), log.Record_Id__c);
  }
}
