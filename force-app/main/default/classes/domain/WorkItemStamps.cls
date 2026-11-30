/**
 * @description System-maintained fields of Work_Item__c (all read-only for users):
 * - Reporter__c: the creator, never changed afterwards;
 * - Status_Changed_At__c: when the status last changed (UTC);
 * - Completed_At__c: set on entering a DONE status, kept while DONE, cleared on leaving;
 * - Archived_At__c / Archived_By__c: set on archiving, cleared on restoring, otherwise kept.
 * Runs after the category sync, so Status_Category__c is current.
 */
public with sharing class WorkItemStamps {
  /**
   * @description Stamps new items.
   * @param items new items
   */
  public static void onInsert(List<Work_Item__c> items) {
    Datetime now = Datetime.now();
    for (Work_Item__c item : items) {
      item.Reporter__c = UserInfo.getUserId();
      item.Status_Changed_At__c = now;
      item.Completed_At__c = isDone(item) ? now : null;
      stampArchive(item, item.Is_Archived__c == true, now);
    }
  }

  /**
   * @description Stamps changed items and keeps the stamps users can't change.
   * @param items items after the change
   * @param oldMap items before the change
   */
  public static void onUpdate(
    List<Work_Item__c> items,
    Map<Id, SObject> oldMap
  ) {
    Datetime now = Datetime.now();
    for (Work_Item__c item : items) {
      Work_Item__c old = (Work_Item__c) oldMap.get(item.Id);
      item.Reporter__c = old.Reporter__c;
      item.Status_Changed_At__c = WorkItemValidator.changed(
          item,
          old,
          Work_Item__c.Status_Key__c
        )
        ? now
        : old.Status_Changed_At__c;
      item.Completed_At__c = completedAt(item, old, now);
      if (item.Is_Archived__c == old.Is_Archived__c) {
        item.Archived_At__c = old.Archived_At__c;
        item.Archived_By__c = old.Archived_By__c;
      } else {
        stampArchive(item, item.Is_Archived__c, now);
      }
    }
  }

  private static Datetime completedAt(
    Work_Item__c item,
    Work_Item__c old,
    Datetime now
  ) {
    if (!isDone(item)) {
      return null;
    }
    return isDone(old) ? old.Completed_At__c : now;
  }

  private static void stampArchive(
    Work_Item__c item,
    Boolean archived,
    Datetime now
  ) {
    item.Archived_At__c = archived ? now : null;
    item.Archived_By__c = archived ? UserInfo.getUserId() : null;
  }

  private static Boolean isDone(Work_Item__c item) {
    return item.Status_Category__c == WorkflowDefinition.DONE;
  }
}
