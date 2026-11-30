/**
 * @description Archive and restore follow a parent to its subtasks:
 * - archiving a parent archives its active subtasks;
 * - restoring a parent restores the subtasks archived with it or after it (Archived_At__c
 *   at or after the parent's), so a subtask archived on its own earlier stays archived.
 * Subtasks in the same save are left as they are. Runs after update, in SYSTEM_MODE: an
 * invariant (decision 1.6). A failure fails the parent's save with the subtask's error.
 */
public with sharing class WorkItemArchiveCascade {
  /**
   * @description Cascades archive/restore of parents to their subtasks.
   * @param newMap items after the change
   * @param oldMap items before the change
   */
  public static void cascade(Map<Id, SObject> newMap, Map<Id, SObject> oldMap) {
    Set<Id> archived = new Set<Id>();
    Map<Id, Datetime> restoredSince = new Map<Id, Datetime>();
    for (SObject record : newMap.values()) {
      Work_Item__c item = (Work_Item__c) record;
      Work_Item__c old = (Work_Item__c) oldMap.get(item.Id);
      if (item.Parent__c != null || item.Is_Archived__c == old.Is_Archived__c) {
        continue;
      }
      if (item.Is_Archived__c) {
        archived.add(item.Id);
      } else {
        restoredSince.put(item.Id, old.Archived_At__c);
      }
    }
    if (archived.isEmpty() && restoredSince.isEmpty()) {
      return;
    }
    save(subtaskChanges(archived, restoredSince, newMap.keySet()), newMap);
  }

  // Saves the subtask changes; a failure fails the parents' save with the subtask's error.
  private static void save(
    List<Work_Item__c> changes,
    Map<Id, SObject> newMap
  ) {
    if (changes.isEmpty()) {
      return;
    }
    try {
      Database.update(changes, System.AccessLevel.SYSTEM_MODE);
    } catch (DmlException e) {
      ErrorDto error = ErrorDto.fromDmlException(e)[0];
      for (Id parentId : changesByParent(changes)) {
        newMap.get(parentId)
          .addError(ErrorCodes.format(error.code, error.message));
      }
    }
  }

  private static List<Work_Item__c> subtaskChanges(
    Set<Id> archived,
    Map<Id, Datetime> restoredSince,
    Set<Id> inSave
  ) {
    Set<Id> parentIds = new Set<Id>(archived);
    parentIds.addAll(restoredSince.keySet());
    List<Work_Item__c> changes = new List<Work_Item__c>();
    for (Work_Item__c subtask : [
      SELECT Id, Parent__c, Is_Archived__c, Archived_At__c
      FROM Work_Item__c
      WHERE Parent__c IN :parentIds AND Id NOT IN :inSave
      WITH SYSTEM_MODE
    ]) {
      if (archived.contains(subtask.Parent__c) && !subtask.Is_Archived__c) {
        changes.add(newChange(subtask, true));
      } else if (
        restoredSince.containsKey(subtask.Parent__c) &&
        subtask.Is_Archived__c &&
        isArchivedSince(subtask, restoredSince.get(subtask.Parent__c))
      ) {
        changes.add(newChange(subtask, false));
      }
    }
    return changes;
  }

  private static Boolean isArchivedSince(Work_Item__c subtask, Datetime since) {
    return since == null ||
      (subtask.Archived_At__c != null &&
      subtask.Archived_At__c >= since);
  }

  private static Work_Item__c newChange(Work_Item__c subtask, Boolean archive) {
    return new Work_Item__c(
      Id = subtask.Id,
      Parent__c = subtask.Parent__c,
      Is_Archived__c = archive
    );
  }

  private static Set<Id> changesByParent(List<Work_Item__c> changes) {
    Set<Id> parentIds = new Set<Id>();
    for (Work_Item__c change : changes) {
      parentIds.add(change.Parent__c);
    }
    return parentIds;
  }
}
