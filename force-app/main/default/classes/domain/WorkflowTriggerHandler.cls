/**
 * @description Invariants of Workflow__c, however it is saved (service, REST, Data Loader):
 * - the definition is valid ({@link WorkflowDefinition#validate()}), else [VALIDATION];
 * - Schema_Version__c mirrors the definition;
 * - Version__c starts at 1 and goes up by one whenever the definition changes, and only
 *   then (the optimistic lock compares it);
 * - Unique_Key__c = the project ID, so a project has one workflow.
 * Changed definitions are dropped from the {@link WorkflowDefinitions} cache.
 */
public with sharing class WorkflowTriggerHandler extends TriggerHandler {
  /**
   * @description Validates and stamps new workflows.
   * @param newRecords new workflows
   */
  public override void beforeInsert(List<SObject> newRecords) {
    for (Workflow__c workflow : (List<Workflow__c>) newRecords) {
      workflow.Unique_Key__c = workflow.Project__c;
      workflow.Version__c = 1;
      validate(workflow);
    }
  }

  /**
   * @description Validates changed definitions and bumps their version.
   * @param newRecords workflows after the change
   * @param oldMap workflows before the change
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    for (Workflow__c workflow : (List<Workflow__c>) newRecords) {
      Workflow__c old = (Workflow__c) oldMap.get(workflow.Id);
      workflow.Unique_Key__c = workflow.Project__c;
      if (workflow.Definition__c == old.Definition__c) {
        workflow.Version__c = old.Version__c;
      } else {
        workflow.Version__c = (old.Version__c == null ? 0 : old.Version__c) + 1;
        validate(workflow);
      }
    }
  }

  /**
   * @description Drops cached definitions of new workflows.
   * @param newMap new workflows
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    ActivityPublisher.instance.publishChanges(newMap.values(), null);
    forgetCached(newMap.values());
  }

  /**
   * @description Drops cached definitions of changed workflows.
   * @param newMap workflows after the change
   * @param oldMap workflows before the change
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    ActivityPublisher.instance.publishChanges(newMap.values(), oldMap);
    forgetCached(newMap.values());
  }

  private static void validate(Workflow__c workflow) {
    List<String> errors;
    try {
      WorkflowDefinition definition = WorkflowDefinition.parse(
        workflow.Definition__c
      );
      errors = definition.validate();
      workflow.Schema_Version__c = definition.schemaVersion;
    } catch (ValidationException e) {
      errors = new List<String>{ e.getMessage() };
    }
    if (!errors.isEmpty()) {
      workflow.Definition__c.addError(
        ErrorCodes.format(ErrorCodes.VALIDATION, String.join(errors, ' '))
      );
    }
  }

  private static void forgetCached(List<SObject> workflows) {
    Set<Id> projectIds = new Set<Id>();
    for (Workflow__c workflow : (List<Workflow__c>) workflows) {
      projectIds.add(workflow.Project__c);
    }
    WorkflowDefinitions.forget(projectIds);
  }
}
