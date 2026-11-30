/**
 * @description Reads Workflow__c records the user can see (USER_MODE).
 */
public with sharing class WorkflowSelector extends SelectorBase {
  /** @description Selector instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkflowSelector instance {
    get {
      if (instance == null) {
        instance = new WorkflowSelector();
      }
      return instance;
    }
    private set;
  }

  protected override Schema.SObjectType getSObjectType() {
    return Workflow__c.SObjectType;
  }

  protected override List<String> getRelationshipFields() {
    return new List<String>{ 'Project__r.Workspace__c' };
  }

  protected override List<Schema.SObjectField> getFields() {
    return new List<Schema.SObjectField>{
      Workflow__c.Project__c,
      Workflow__c.Definition__c,
      Workflow__c.Version__c,
      Workflow__c.Schema_Version__c,
      Workflow__c.Template_Key__c
    };
  }

  /**
   * @description Workflows of these projects.
   * @param projectIds projects
   * @return visible workflows
   */
  public List<Workflow__c> selectByProjectIds(Set<Id> projectIds) {
    return (List<Workflow__c>) query(
      'Project__c IN :projectIds',
      new Map<String, Object>{ 'projectIds' => projectIds }
    );
  }
}
