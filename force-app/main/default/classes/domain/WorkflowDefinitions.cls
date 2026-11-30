/**
 * @description Parsed workflow definitions by project, cached for the transaction. Used by
 * domain invariants (category sync now; status and transition checks in task 2.6), so it
 * reads in SYSTEM_MODE (decision 1.6): the rules must hold whoever saves the item.
 * The Workflow trigger calls {@link #forget(Set<Id>)} when a definition changes.
 */
public with sharing class WorkflowDefinitions {
  private static final Map<Id, WorkflowDefinition> CACHE = new Map<Id, WorkflowDefinition>();

  /**
   * @description Definitions of these projects' workflows. A project without a workflow, or
   * with a definition that can't be parsed, is missing from the result.
   * @param projectIds projects
   * @return definition by project ID
   */
  public static Map<Id, WorkflowDefinition> forProjects(Set<Id> projectIds) {
    Set<Id> missing = new Set<Id>(projectIds);
    missing.removeAll(CACHE.keySet());
    missing.remove(null);
    if (!missing.isEmpty()) {
      load(missing);
    }
    Map<Id, WorkflowDefinition> result = new Map<Id, WorkflowDefinition>();
    for (Id projectId : projectIds) {
      if (CACHE.get(projectId) != null) {
        result.put(projectId, CACHE.get(projectId));
      }
    }
    return result;
  }

  /**
   * @description Drops cached definitions, so the next read sees the saved ones.
   * @param projectIds projects whose workflow changed
   */
  public static void forget(Set<Id> projectIds) {
    for (Id projectId : projectIds) {
      CACHE.remove(projectId);
    }
  }

  private static void load(Set<Id> projectIds) {
    for (Id projectId : projectIds) {
      CACHE.put(projectId, null); // remember "no workflow" too
    }
    for (Workflow__c workflow : [
      SELECT Project__c, Definition__c
      FROM Workflow__c
      WHERE Project__c IN :projectIds
      WITH SYSTEM_MODE
    ]) {
      try {
        CACHE.put(
          workflow.Project__c,
          WorkflowDefinition.parse(workflow.Definition__c)
        );
      } catch (ValidationException e) {
        Logger.warn('WorkflowDefinitions.load', e.getMessage())
          .withRecordId(workflow.Id);
        Logger.flush();
      }
    }
  }
}
