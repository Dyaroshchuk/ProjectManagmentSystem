/**
 * Guards the starter workflows (Workflow_Template__mdt): the three templates exist, exactly
 * one is the default, and every definition is well-formed JSON a project can copy. The full
 * rule set moves into WorkflowDefinition.validate() (task 2.2); these checks keep the
 * shipped records honest until then and afterwards.
 */
@IsTest
private class WorkflowTemplateContractTest {
  private static final Pattern KEY_FORMAT = Pattern.compile(
    '^[A-Z][A-Z0-9_]{0,39}$'
  );
  private static final Set<String> CATEGORIES = new Set<String>{
    'NOT_STARTED',
    'IN_PROGRESS',
    'DONE'
  };

  // SOQL, not getInstance()/getAll(): those return only the first 255 characters of a
  // long text area, which cuts the JSON.
  private static Map<String, Object> definitionOf(String developerName) {
    Workflow_Template__mdt template = [
      SELECT Definition__c
      FROM Workflow_Template__mdt
      WHERE DeveloperName = :developerName
      WITH SYSTEM_MODE
    ];
    return (Map<String, Object>) JSON.deserializeUntyped(
      template.Definition__c
    );
  }

  /**
   * Status key => category, asserting key format, uniqueness and known categories.
   * @param name template name, for assertion messages
   * @param definition parsed workflow JSON
   * @return category by status key
   */
  private static Map<String, String> categoriesByKey(
    String name,
    Map<String, Object> definition
  ) {
    Map<String, String> categoryByKey = new Map<String, String>();
    for (Object raw : (List<Object>) definition.get('statuses')) {
      Map<String, Object> status = (Map<String, Object>) raw;
      String key = (String) status.get('key');
      String category = (String) status.get('category');
      Assert.isTrue(KEY_FORMAT.matcher(key).matches(), name + ': key ' + key);
      Assert.isFalse(
        categoryByKey.containsKey(key),
        name + ': duplicate ' + key
      );
      Assert.isTrue(CATEGORIES.contains(category), name + ': ' + category);
      Assert.isNotNull(status.get('label'), name + ': label of ' + key);
      categoryByKey.put(key, category);
    }
    return categoryByKey;
  }

  private static void assertTransitionsReferToStatuses(
    String name,
    Map<String, Object> definition,
    Set<String> keys
  ) {
    Map<String, Object> transitions = (Map<String, Object>) definition.get(
      'transitions'
    );
    if (transitions == null) {
      return; // no transitions: every move is allowed
    }
    for (String fromKey : transitions.keySet()) {
      Assert.isTrue(keys.contains(fromKey), name + ': from ' + fromKey);
      for (Object toKey : (List<Object>) transitions.get(fromKey)) {
        Assert.isTrue(keys.contains((String) toKey), name + ': to ' + toKey);
      }
    }
  }

  @IsTest
  static void threeTemplatesWithSimpleAsTheOnlyDefault() {
    Map<String, Workflow_Template__mdt> templates = Workflow_Template__mdt.getAll();
    Assert.isTrue(
      templates.keySet()
        .containsAll(new Set<String>{ 'Simple', 'Software', 'Content' }),
      'starter templates: ' + templates.keySet()
    );
    List<String> defaults = new List<String>();
    Set<Decimal> sortOrders = new Set<Decimal>();
    for (Workflow_Template__mdt template : templates.values()) {
      if (template.Is_Default__c) {
        defaults.add(template.DeveloperName);
      }
      Assert.isNotNull(template.Sort_Order__c, template.DeveloperName);
      sortOrders.add(template.Sort_Order__c);
    }
    Assert.areEqual(new List<String>{ 'Simple' }, defaults, 'one default');
    Assert.areEqual(templates.size(), sortOrders.size(), 'unique sort order');
  }

  @IsTest
  static void everyDefinitionIsWellFormed() {
    for (String name : Workflow_Template__mdt.getAll().keySet()) {
      Map<String, Object> definition = definitionOf(name);
      Assert.areEqual(1, definition.get('schemaVersion'), name);
      Map<String, String> categoryByKey = categoriesByKey(name, definition);
      Assert.isTrue(
        new Set<String>(categoryByKey.values()).contains('DONE'),
        name + ': needs a DONE status'
      );
      String defaultStatus = (String) definition.get('defaultStatus');
      Assert.isTrue(
        categoryByKey.containsKey(defaultStatus),
        name + ': default'
      );
      Assert.areNotEqual('DONE', categoryByKey.get(defaultStatus), name);
      assertTransitionsReferToStatuses(
        name,
        definition,
        categoryByKey.keySet()
      );
    }
  }

  @IsTest
  static void templatesShowBothTransitionModes() {
    Assert.isNotNull(definitionOf('Software').get('transitions'), 'restricted');
    Assert.isNull(definitionOf('Content').get('transitions'), 'free moves');
    // A reopened parent moves to the first IN_PROGRESS status, reached from DONE.
    Map<String, Object> transitions = (Map<String, Object>) definitionOf(
        'Simple'
      )
      .get('transitions');
    Assert.isTrue(
      ((List<Object>) transitions.get('DONE')).contains('IN_PROGRESS')
    );
  }

  @IsTest
  static void pmimpUserCanReadTheTemplates() {
    User user = PmimpTestData.createUser('TemplateReader', PmimpTestData.USER);
    Integer visible;
    System.runAs(user) {
      visible = [
        SELECT COUNT()
        FROM Workflow_Template__mdt
        WHERE DeveloperName IN ('Simple', 'Software', 'Content')
        WITH USER_MODE
      ];
    }
    Assert.areEqual(3, visible, 'the template picker queries in user mode');
  }
}
