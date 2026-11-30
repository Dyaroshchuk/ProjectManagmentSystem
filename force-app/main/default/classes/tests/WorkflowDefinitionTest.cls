/**
 * Every validation rule has a positive and a negative case. Most negative cases assert
 * through assertOneError / assertInvalidJson, which PMD can't see into.
 */
@SuppressWarnings('PMD.ApexUnitTestClassShouldHaveAsserts')
@IsTest
private class WorkflowDefinitionTest {
  // The design's example workflow (also the Simple template).
  private static final String SIMPLE =
    '{"schemaVersion":1,"defaultStatus":"TODO","statuses":[' +
    '{"key":"TODO","label":"To Do","category":"NOT_STARTED","order":1,"color":"#9AA5B1"},' +
    '{"key":"IN_PROGRESS","label":"In Progress","category":"IN_PROGRESS","order":2},' +
    '{"key":"DONE","label":"Done","category":"DONE","order":3}],' +
    '"transitions":{"TODO":["IN_PROGRESS"],"IN_PROGRESS":["TODO","DONE"],"DONE":["IN_PROGRESS"]}}';

  private static WorkflowDefinition simple() {
    return WorkflowDefinition.parse(SIMPLE);
  }

  private static WorkflowDefinition.Status status(
    String key,
    String category,
    Integer order
  ) {
    WorkflowDefinition.Status s = new WorkflowDefinition.Status();
    s.key = key;
    s.label = key;
    s.category = category;
    s.order = order;
    return s;
  }

  private static void assertOneError(
    WorkflowDefinition definition,
    String expected
  ) {
    List<String> errors = definition.validate();
    Assert.areEqual(new List<String>{ expected }, errors);
  }

  private static void assertInvalidJson(String text) {
    try {
      WorkflowDefinition.parse(text);
      Assert.fail('expected a ValidationException for ' + text);
    } catch (ValidationException e) {
      Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
      Assert.areEqual('definition', e.getField());
      Assert.areEqual(Label.PMIMP_Error_Workflow_Invalid_Json, e.getMessage());
    }
  }

  @IsTest
  static void parsesTheDesignExample() {
    WorkflowDefinition definition = simple();
    Assert.areEqual(1, definition.schemaVersion);
    Assert.areEqual('TODO', definition.getDefaultStatus());
    Assert.areEqual(3, definition.statuses.size());
    Assert.areEqual('#9AA5B1', definition.getStatus('TODO').color);
    Assert.areEqual(
      new Set<String>{ 'TODO', 'IN_PROGRESS', 'DONE' },
      definition.getStatusKeys()
    );
    Assert.isTrue(definition.validate().isEmpty(), 'the example is valid');
  }

  @IsTest
  static void ignoresUnknownAttributes() {
    WorkflowDefinition definition = WorkflowDefinition.parse(
      SIMPLE.replace('"schemaVersion":1', '"schemaVersion":1,"wipLimit":5')
    );
    Assert.isTrue(definition.validate().isEmpty());
  }

  @IsTest
  static void serializeRoundTripsAndKeepsTransitionsAbsent() {
    WorkflowDefinition again = WorkflowDefinition.parse(simple().serialize());
    // Compare as parsed JSON: map key order isn't stable between serializations.
    Assert.areEqual(
      JSON.deserializeUntyped(SIMPLE),
      JSON.deserializeUntyped(again.serialize())
    );
    Assert.isTrue(again.isTransitionAllowed('TODO', 'IN_PROGRESS'));

    WorkflowDefinition free = simple();
    free.transitions = null;
    String json = free.serialize();
    Assert.isFalse(json.contains('transitions'), json);
    Assert.isNull(WorkflowDefinition.parse(json).transitions);
  }

  @IsTest
  static void rejectsTextThatIsNotAWorkflowObject() {
    assertInvalidJson(null);
    assertInvalidJson('  ');
    assertInvalidJson('{"schemaVersion":1,');
    assertInvalidJson('[1,2]');
    assertInvalidJson('{"statuses":"TODO"}');
    assertInvalidJson('null');
  }

  @IsTest
  static void transitionsFollowTheMap() {
    WorkflowDefinition definition = simple();
    Assert.isTrue(definition.isTransitionAllowed('TODO', 'IN_PROGRESS'));
    Assert.isTrue(definition.isTransitionAllowed('DONE', 'IN_PROGRESS'));
    Assert.isFalse(definition.isTransitionAllowed('TODO', 'DONE'), 'skip');
    Assert.isFalse(definition.isTransitionAllowed('DONE', 'TODO'));
  }

  @IsTest
  static void stayingInTheSameStatusIsAlwaysAllowed() {
    WorkflowDefinition definition = simple();
    definition.transitions.remove('DONE');
    Assert.isTrue(definition.isTransitionAllowed('DONE', 'DONE'), 'reorder');
    Assert.isFalse(
      definition.isTransitionAllowed('DONE', 'IN_PROGRESS'),
      'a status without an entry has no outgoing moves'
    );
  }

  @IsTest
  static void withoutTransitionsEveryMoveIsAllowed() {
    WorkflowDefinition definition = simple();
    definition.transitions = null;
    Assert.isTrue(definition.isTransitionAllowed('TODO', 'DONE'));
    Assert.isTrue(definition.isTransitionAllowed('DONE', 'TODO'));
  }

  @IsTest
  static void unknownStatusesAreNeverAllowed() {
    WorkflowDefinition definition = simple();
    definition.transitions = null;
    Assert.isFalse(definition.isTransitionAllowed('TODO', 'GONE'));
    Assert.isFalse(definition.isTransitionAllowed('GONE', 'TODO'));
    Assert.isFalse(definition.isTransitionAllowed(null, 'TODO'));
    Assert.isFalse(definition.isTransitionAllowed('GONE', 'GONE'));
  }

  @IsTest
  static void statusKeysAreCaseSensitive() {
    WorkflowDefinition definition = simple();
    Assert.isNull(definition.getStatus('done'));
    Assert.isNull(definition.getCategory('Done'));
    Assert.isFalse(definition.isTransitionAllowed('todo', 'IN_PROGRESS'));
    Assert.isFalse(definition.isTransitionAllowed('TODO', 'in_progress'));
    Assert.isFalse(definition.isTransitionAllowed('DONE', 'done'));
  }

  @IsTest
  static void categoryOfAStatus() {
    WorkflowDefinition definition = simple();
    Assert.areEqual(
      WorkflowDefinition.NOT_STARTED,
      definition.getCategory('TODO')
    );
    Assert.areEqual(WorkflowDefinition.DONE, definition.getCategory('DONE'));
    Assert.isNull(definition.getCategory('GONE'));
    Assert.isNull(definition.getCategory(null));
  }

  @IsTest
  static void firstInProgressFollowsColumnOrderNotListOrder() {
    WorkflowDefinition definition = simple();
    definition.statuses = new List<WorkflowDefinition.Status>{
      status('REVIEW', WorkflowDefinition.IN_PROGRESS, 3),
      status('DONE', WorkflowDefinition.DONE, 4),
      status('TODO', WorkflowDefinition.NOT_STARTED, 1),
      status('DOING', WorkflowDefinition.IN_PROGRESS, 2)
    };
    Assert.areEqual('DOING', definition.firstInProgressStatus());
  }

  @IsTest
  static void firstInProgressFallsBackToTheDefaultStatus() {
    WorkflowDefinition definition = simple();
    definition.statuses.remove(1); // IN_PROGRESS
    Assert.areEqual('TODO', definition.firstInProgressStatus());
  }

  @IsTest
  static void statusesWithoutAnOrderGoLast() {
    WorkflowDefinition definition = simple();
    definition.statuses = new List<WorkflowDefinition.Status>{
      status('LATER', WorkflowDefinition.NOT_STARTED, null),
      status('DONE', WorkflowDefinition.DONE, 2),
      null,
      status('TODO', WorkflowDefinition.NOT_STARTED, 1)
    };
    List<String> keys = new List<String>();
    for (WorkflowDefinition.Status s : definition.orderedStatuses()) {
      keys.add(s.key);
    }
    Assert.areEqual(new List<String>{ 'TODO', 'DONE', 'LATER' }, keys);
  }

  @IsTest
  static void rejectsAnUnsupportedSchemaVersion() {
    WorkflowDefinition definition = simple();
    definition.schemaVersion = 2;
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Schema_Version,
        new List<Object>{ 2 }
      )
    );
    definition.schemaVersion = null;
    Assert.areEqual(1, definition.validate().size(), 'missing version');
  }

  @IsTest
  static void rejectsAWorkflowWithoutStatuses() {
    WorkflowDefinition definition = simple();
    definition.statuses = null;
    assertOneError(definition, Label.PMIMP_Error_Workflow_No_Statuses);
    definition.statuses = new List<WorkflowDefinition.Status>();
    assertOneError(definition, Label.PMIMP_Error_Workflow_No_Statuses);
  }

  @IsTest
  static void keysMustMatchTheFormat() {
    for (
      String bad : new List<String>{
        'todo',
        '1TODO',
        'TO-DO',
        'A' + 'B'.repeat(40)
      }
    ) {
      WorkflowDefinition definition = simple();
      definition.statuses.add(status(bad, WorkflowDefinition.NOT_STARTED, 9));
      assertOneError(
        definition,
        String.format(
          Label.PMIMP_Error_Workflow_Invalid_Key,
          new List<Object>{ bad }
        )
      );
    }
    WorkflowDefinition definition = simple();
    definition.statuses.add(
      status('A' + 'B'.repeat(39), WorkflowDefinition.NOT_STARTED, 9)
    );
    definition.statuses.add(status('X', WorkflowDefinition.NOT_STARTED, 10));
    definition.statuses.add(
      status('IN_QA_2', WorkflowDefinition.IN_PROGRESS, 11)
    );
    Assert.isTrue(definition.validate().isEmpty(), '1 to 40 characters');
  }

  @IsTest
  static void missingKeyOrEmptyStatusIsInvalid() {
    WorkflowDefinition definition = simple();
    definition.statuses.add(status(null, WorkflowDefinition.NOT_STARTED, 9));
    definition.statuses.add(null);
    Assert.areEqual(2, definition.validate().size());
  }

  @IsTest
  static void keysMustBeUnique() {
    WorkflowDefinition definition = simple();
    definition.statuses.add(status('TODO', WorkflowDefinition.IN_PROGRESS, 9));
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Duplicate_Key,
        new List<Object>{ 'TODO' }
      )
    );
  }

  @IsTest
  static void everyStatusNeedsALabel() {
    WorkflowDefinition definition = simple();
    definition.getStatus('DONE').label = ' ';
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Label_Required,
        new List<Object>{ 'DONE' }
      )
    );
  }

  @IsTest
  static void categoriesMustBeKnown() {
    WorkflowDefinition definition = simple();
    definition.getStatus('IN_PROGRESS').category = 'BLOCKED';
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Invalid_Category,
        new List<Object>{ 'IN_PROGRESS', 'BLOCKED' }
      )
    );
  }

  @IsTest
  static void needsADoneStatus() {
    WorkflowDefinition definition = simple();
    definition.getStatus('DONE').category = WorkflowDefinition.IN_PROGRESS;
    assertOneError(definition, Label.PMIMP_Error_Workflow_No_Done);
  }

  @IsTest
  static void defaultStatusMustExist() {
    WorkflowDefinition definition = simple();
    definition.defaultStatus = 'BACKLOG';
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Default_Missing,
        new List<Object>{ 'BACKLOG' }
      )
    );
  }

  @IsTest
  static void defaultStatusMustNotBeDone() {
    WorkflowDefinition definition = simple();
    definition.defaultStatus = 'DONE';
    assertOneError(
      definition,
      String.format(
        Label.PMIMP_Error_Workflow_Default_Done,
        new List<Object>{ 'DONE' }
      )
    );
  }

  @IsTest
  static void transitionsMustUseExistingKeys() {
    WorkflowDefinition definition = simple();
    definition.transitions.get('TODO').add('GONE');
    definition.transitions.put('LOST', new List<String>{ 'DONE' });
    definition.transitions.put('EMPTY', null); // no targets: nothing to check
    List<String> errors = definition.validate();
    Assert.areEqual(
      new Set<String>{
        String.format(
          Label.PMIMP_Error_Workflow_Unknown_Transition,
          new List<Object>{ 'TODO', 'GONE' }
        ),
        String.format(
          Label.PMIMP_Error_Workflow_Unknown_Transition,
          new List<Object>{ 'LOST', 'DONE' }
        )
      },
      new Set<String>(errors)
    );
    Assert.areEqual(2, errors.size());
  }

  @IsTest
  static void reportsEveryProblemAtOnce() {
    WorkflowDefinition definition = simple();
    definition.schemaVersion = 7;
    definition.defaultStatus = 'DONE';
    definition.getStatus('TODO').label = null;
    Assert.areEqual(3, definition.validate().size());
  }

  @IsTest
  static void requireValidThrowsAllProblemsAsValidation() {
    WorkflowDefinition definition = simple();
    definition.defaultStatus = 'DONE';
    definition.getStatus('TODO').label = '';
    try {
      definition.requireValid();
      Assert.fail('expected a ValidationException');
    } catch (ValidationException e) {
      List<String> errors = definition.validate();
      Assert.areEqual(ErrorCodes.VALIDATION, e.getCode());
      Assert.areEqual('definition', e.getField());
      Assert.areEqual(errors[0], e.getMessage());
      Assert.areEqual(errors, e.getDetails().get('errors'));
      ErrorDto dto = ErrorDto.fromException(e);
      Assert.areEqual(ErrorCodes.VALIDATION, dto.code, 'API payload');
      Assert.areEqual(errors[0], dto.message);
    }
  }

  @IsTest
  static void requireValidPassesAValidWorkflow() {
    WorkflowDefinition definition = simple();
    Exception thrown;
    try {
      definition.requireValid();
    } catch (ValidationException e) {
      thrown = e;
    }
    Assert.isNull(thrown, 'a valid workflow passes');
  }

  @IsTest
  static void everyShippedTemplateIsValid() {
    for (Workflow_Template__mdt template : [
      SELECT DeveloperName, Definition__c
      FROM Workflow_Template__mdt
      WITH SYSTEM_MODE
    ]) {
      Assert.areEqual(
        new List<String>(),
        WorkflowDefinition.parse(template.Definition__c).validate(),
        template.DeveloperName
      );
    }
  }
}
