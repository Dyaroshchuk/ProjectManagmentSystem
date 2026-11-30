/**
 * @description A DONE parent reopens when one of its subtasks is no longer done: a subtask
 * leaves DONE, an open subtask is added, or an open item is moved under it. The parent
 * moves to the first IN_PROGRESS status of its workflow (fallback: defaultStatus) as a
 * system move (no transition check).
 *
 * The save must confirm it: services set {@link #confirmed} from the request's
 * {@code confirmParentReopen}; without it the subtask fails with CONFIRMATION_REQUIRED
 * (409), so the UI can warn and repeat the call. Status remaps (system moves) never reopen.
 */
public with sharing class ParentReopen {
  /** @description Set by services when the caller confirmed reopening; reset in a finally. */
  public static Boolean confirmed = false;

  /**
   * @description Before save: fails subtasks that would reopen a parent without confirmation.
   * @param items items being saved (new values)
   * @param oldMap previous values on update, null on insert
   */
  public static void check(List<Work_Item__c> items, Map<Id, SObject> oldMap) {
    if (confirmed || WorkItemValidator.systemMove) {
      return;
    }
    Map<Id, Work_Item__c> parents = doneParents(items, oldMap);
    for (Work_Item__c item : items) {
      Work_Item__c parent = parents.get(item.Parent__c);
      if (parent != null && reopens(item, old(item, oldMap))) {
        WorkItemValidator.fail(
          item,
          Work_Item__c.Status_Key__c,
          ErrorCodes.format(
            ErrorCodes.CONFIRMATION_REQUIRED,
            String.format(
              Label.PMIMP_Error_WorkItem_Reopen_Confirm,
              new List<Object>{ parent.Name }
            )
          )
        );
      }
    }
  }

  /**
   * @description After save: reopens the DONE parents of reopening subtasks.
   * @param items items saved (new values)
   * @param oldMap previous values on update, null on insert
   */
  public static void reopen(List<Work_Item__c> items, Map<Id, SObject> oldMap) {
    if (WorkItemValidator.systemMove) {
      return;
    }
    Map<Id, Work_Item__c> parents = doneParents(items, oldMap);
    if (parents.isEmpty()) {
      return;
    }
    Set<Id> projectIds = new Set<Id>();
    for (Work_Item__c parent : parents.values()) {
      projectIds.add(parent.Project__c);
    }
    Map<Id, WorkflowDefinition> definitions = WorkflowDefinitions.forProjects(
      projectIds
    );
    List<Work_Item__c> reopened = new List<Work_Item__c>();
    for (Work_Item__c parent : parents.values()) {
      WorkflowDefinition definition = definitions.get(parent.Project__c);
      if (definition != null) {
        reopened.add(
          new Work_Item__c(
            Id = parent.Id,
            Status_Key__c = definition.firstInProgressStatus()
          )
        );
      }
    }
    WorkItemValidator.systemMove = true;
    try {
      Database.update(reopened, System.AccessLevel.SYSTEM_MODE);
    } finally {
      WorkItemValidator.systemMove = false;
    }
  }

  // DONE, active parents of items that reopen them; parents in the same save are skipped
  // (their own new status decides).
  private static Map<Id, Work_Item__c> doneParents(
    List<Work_Item__c> items,
    Map<Id, SObject> oldMap
  ) {
    Set<Id> parentIds = new Set<Id>();
    Set<Id> inSave = new Set<Id>();
    for (Work_Item__c item : items) {
      if (item.Id != null) {
        inSave.add(item.Id);
      }
      if (item.Parent__c != null && reopens(item, old(item, oldMap))) {
        parentIds.add(item.Parent__c);
      }
    }
    parentIds.removeAll(inSave);
    if (parentIds.isEmpty()) {
      return new Map<Id, Work_Item__c>();
    }
    return new Map<Id, Work_Item__c>(
      [
        SELECT Id, Name, Project__c
        FROM Work_Item__c
        WHERE
          Id IN :parentIds
          AND Status_Category__c = :WorkflowDefinition.DONE
          AND Is_Archived__c = FALSE
        WITH SYSTEM_MODE
      ]
    );
  }

  // An open, active subtask that is new, just left DONE, or just got this parent.
  private static Boolean reopens(Work_Item__c item, Work_Item__c old) {
    if (
      item.Is_Archived__c || item.Status_Category__c == WorkflowDefinition.DONE
    ) {
      return false;
    }
    return old == null ||
      old.Status_Category__c == WorkflowDefinition.DONE ||
      old.Parent__c != item.Parent__c ||
      old.Is_Archived__c;
  }

  private static Work_Item__c old(Work_Item__c item, Map<Id, SObject> oldMap) {
    return oldMap == null ? null : (Work_Item__c) oldMap.get(item.Id);
  }
}
