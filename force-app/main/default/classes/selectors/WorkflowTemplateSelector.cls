/**
 * @description Reads the workflow templates (Workflow_Template__mdt), once per transaction.
 * SOQL, not getAll()/getInstance(): those cut Definition__c to 255 characters
 * (decision 2.1). There are only a few templates.
 */
public with sharing class WorkflowTemplateSelector {
  /** @description Selector instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkflowTemplateSelector instance {
    get {
      if (instance == null) {
        instance = new WorkflowTemplateSelector();
      }
      return instance;
    }
    private set;
  }

  // By DeveloperName; the default template also under ''.
  private Map<String, Workflow_Template__mdt> templateByKey;

  /**
   * @description A template by DeveloperName; blank means the default template.
   * @param templateKey DeveloperName, or blank
   * @return the template with DeveloperName and Definition__c
   * @throws ValidationException for an unknown template (field templateKey)
   */
  public Workflow_Template__mdt require(String templateKey) {
    Workflow_Template__mdt template = templatesByKey()
      .get(String.isBlank(templateKey) ? '' : templateKey);
    if (template == null) {
      throw (ValidationException) new ValidationException(
          String.format(
            Label.PMIMP_Error_Workflow_Unknown_Template,
            new List<Object>{ templateKey }
          )
        )
        .withField('templateKey');
    }
    return template;
  }

  private Map<String, Workflow_Template__mdt> templatesByKey() {
    if (templateByKey == null) {
      templateByKey = new Map<String, Workflow_Template__mdt>();
      for (Workflow_Template__mdt template : [
        SELECT DeveloperName, Definition__c, Is_Default__c
        FROM Workflow_Template__mdt
        WITH USER_MODE
        LIMIT 200
      ]) {
        templateByKey.put(template.DeveloperName, template);
        if (template.Is_Default__c) {
          templateByKey.put('', template);
        }
      }
    }
    return templateByKey;
  }
}
