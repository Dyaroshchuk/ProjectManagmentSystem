/**
 * @description Everything {@link WorkItemValidator} needs about the records around a batch
 * of work items, loaded in a few bulk queries: projects (and their workspaces' archive
 * state), workflows, parents, active members, and subtasks. Items in the batch count with
 * their new values, so one save that changes a parent and its subtasks is judged as a whole.
 *
 * SYSTEM_MODE queries (decision 1.6): the rules must hold whoever saves the item.
 */
public with sharing class WorkItemValidationContext {
  private final Map<Id, Work_Item__c> batchById = new Map<Id, Work_Item__c>();
  private Map<Id, Project__c> projects = new Map<Id, Project__c>();
  private Map<Id, WorkflowDefinition> definitions = new Map<Id, WorkflowDefinition>();
  private final Map<Id, Work_Item__c> parents = new Map<Id, Work_Item__c>();
  private final Set<String> activeMemberKeys = new Set<String>();
  private final Set<Id> itemsWithSubtasks = new Set<Id>();
  private final Map<Id, Integer> openSubtaskCount = new Map<Id, Integer>();

  /**
   * @description Loads the context of a batch.
   * @param items items being saved (new values)
   * @param oldMap previous values on update, null on insert
   */
  public WorkItemValidationContext(
    List<Work_Item__c> items,
    Map<Id, SObject> oldMap
  ) {
    Set<Id> projectIds = new Set<Id>();
    for (Work_Item__c item : items) {
      projectIds.add(item.Project__c);
      if (item.Id != null) {
        batchById.put(item.Id, item);
      }
    }
    projects = new Map<Id, Project__c>(
      [
        SELECT Id, Workspace__c, Is_Archived__c, Workspace__r.Is_Archived__c
        FROM Project__c
        WHERE Id IN :projectIds
        WITH SYSTEM_MODE
      ]
    );
    definitions = WorkflowDefinitions.forProjects(projectIds);
    loadParents(items);
    loadActiveMembers(items);
    if (oldMap != null) {
      loadSubtasks(items);
    }
  }

  /**
   * @description The item's project with archive flags.
   * @param projectId project
   * @return project, or null when it doesn't exist
   */
  public Project__c project(Id projectId) {
    return projects.get(projectId);
  }

  /**
   * @description The project's workflow.
   * @param projectId project
   * @return definition, or null
   */
  public WorkflowDefinition definition(Id projectId) {
    return definitions.get(projectId);
  }

  /**
   * @description A parent item (batch values win).
   * @param parentId parent
   * @return the parent with Name, Project__c, Parent__c, Is_Archived__c, or null
   */
  public Work_Item__c parent(Id parentId) {
    return parents.get(parentId);
  }

  /**
   * @description Whether the user is an active member (and an active user) of a workspace.
   * @param workspaceId workspace
   * @param userId user
   * @return true when active
   */
  public Boolean isActiveMember(Id workspaceId, Id userId) {
    return activeMemberKeys.contains(workspaceId + ':' + userId);
  }

  /**
   * @description Whether an item has subtasks (archived ones included).
   * @param itemId item
   * @return true when it is a parent
   */
  public Boolean hasSubtasks(Id itemId) {
    return itemsWithSubtasks.contains(itemId);
  }

  /**
   * @description Active (not archived) subtasks of a parent that aren't DONE.
   * @param parentId parent
   * @return count
   */
  public Integer openSubtasks(Id parentId) {
    Integer count = openSubtaskCount.get(parentId);
    return count == null ? 0 : count;
  }

  private void loadParents(List<Work_Item__c> items) {
    Set<Id> parentIds = new Set<Id>();
    for (Work_Item__c item : items) {
      if (item.Parent__c != null) {
        parentIds.add(item.Parent__c);
      }
    }
    if (parentIds.isEmpty()) {
      return;
    }
    for (Work_Item__c parent : [
      SELECT Id, Name, Project__c, Parent__c, Is_Archived__c
      FROM Work_Item__c
      WHERE Id IN :parentIds
      WITH SYSTEM_MODE
    ]) {
      Work_Item__c inBatch = batchById.get(parent.Id);
      parents.put(parent.Id, inBatch == null ? parent : inBatch);
    }
  }

  private void loadActiveMembers(List<Work_Item__c> items) {
    Set<Id> workspaceIds = new Set<Id>();
    Set<Id> userIds = new Set<Id>();
    for (Work_Item__c item : items) {
      if (item.Assignee__c != null) {
        workspaceIds.add(item.Workspace__c);
        userIds.add(item.Assignee__c);
      }
    }
    if (userIds.isEmpty()) {
      return;
    }
    for (Workspace_Member__c member : [
      SELECT Workspace__c, User__c
      FROM Workspace_Member__c
      WHERE
        Workspace__c IN :workspaceIds
        AND User__c IN :userIds
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
        AND User__r.IsActive = TRUE
      WITH SYSTEM_MODE
    ]) {
      activeMemberKeys.add(member.Workspace__c + ':' + member.User__c);
    }
  }

  // Subtasks of the updated items: who has any (for "can't become a subtask") and how many
  // active ones aren't DONE (for OPEN_SUBTASKS), with batch values winning.
  private void loadSubtasks(List<Work_Item__c> items) {
    Set<Id> itemIds = batchById.keySet();
    Map<Id, Work_Item__c> subtasks = new Map<Id, Work_Item__c>(
      [
        SELECT Id, Parent__c, Is_Archived__c, Status_Category__c
        FROM Work_Item__c
        WHERE Parent__c IN :itemIds
        WITH SYSTEM_MODE
      ]
    );
    for (Work_Item__c item : items) {
      if (item.Parent__c != null) {
        subtasks.put(item.Id, item); // batch values win; may add a new subtask
      }
    }
    for (Work_Item__c subtask : subtasks.values()) {
      Work_Item__c current = batchById.containsKey(subtask.Id)
        ? batchById.get(subtask.Id)
        : subtask;
      if (current.Parent__c == null || !itemIds.contains(current.Parent__c)) {
        continue;
      }
      itemsWithSubtasks.add(current.Parent__c);
      if (
        !current.Is_Archived__c &&
        current.Status_Category__c != WorkflowDefinition.DONE
      ) {
        openSubtaskCount.put(
          current.Parent__c,
          openSubtasks(current.Parent__c) + 1
        );
      }
    }
  }
}
