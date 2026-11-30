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

  /**
   * @description Every template, in Sort_Order__c order.
   * @return templates
   */
  public List<Workflow_Template__mdt> selectAll() {
    // Sorted here: custom metadata SOQL ignores ORDER BY on custom fields.
    List<Workflow_Template__mdt> templates = [
      SELECT DeveloperName, MasterLabel, Is_Default__c, Sort_Order__c
      FROM Workflow_Template__mdt
      WITH USER_MODE
      LIMIT 200
    ];
    templates.sort(new BySortOrder());
    return templates;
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

  // Sort_Order__c ascending; templates without one go last.
  private class BySortOrder implements Comparator<Workflow_Template__mdt> {
    /**
     * @description Compares two templates by sort order.
     * @param a first template
     * @param b second template
     * @return negative, zero or positive
     */
    public Integer compare(Workflow_Template__mdt a, Workflow_Template__mdt b) {
      Decimal left = a.Sort_Order__c == null ? 999 : a.Sort_Order__c;
      Decimal right = b.Sort_Order__c == null ? 999 : b.Sort_Order__c;
      return left == right ? 0 : (left < right ? -1 : 1);
    }
  }
}
