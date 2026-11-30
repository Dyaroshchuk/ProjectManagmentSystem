/**
 * @description Default board position: a new item without a position, or an item whose
 * status changes without a new position, goes to the bottom of its column (highest
 * Position__c in the project and status + 1, in list order). Positions the service
 * computes (drag and drop, task 3.x) are kept.
 */
public with sharing class WorkItemPositions {
  /**
   * @description Places items at the bottom of their column where needed.
   * @param items items being saved (new values)
   * @param oldMap previous values on update, null on insert
   */
  public static void placeAtBottom(
    List<Work_Item__c> items,
    Map<Id, SObject> oldMap
  ) {
    List<Work_Item__c> toPlace = new List<Work_Item__c>();
    Set<Id> projectIds = new Set<Id>();
    Set<String> statusKeys = new Set<String>();
    for (Work_Item__c item : items) {
      if (
        needsPlace(
          item,
          oldMap == null ? null : (Work_Item__c) oldMap.get(item.Id)
        )
      ) {
        toPlace.add(item);
        projectIds.add(item.Project__c);
        statusKeys.add(item.Status_Key__c);
      }
    }
    if (toPlace.isEmpty()) {
      return;
    }
    Map<String, Decimal> bottomByColumn = bottoms(projectIds, statusKeys);
    for (Work_Item__c item : toPlace) {
      String column = item.Project__c + ':' + item.Status_Key__c;
      Decimal bottom = bottomByColumn.containsKey(column)
        ? bottomByColumn.get(column)
        : 0;
      item.Position__c = bottom + 1;
      bottomByColumn.put(column, item.Position__c);
    }
  }

  private static Boolean needsPlace(Work_Item__c item, Work_Item__c old) {
    if (old == null) {
      return item.Position__c == null;
    }
    return WorkItemValidator.changed(item, old, Work_Item__c.Status_Key__c) &&
      item.Position__c == old.Position__c;
  }

  // Highest position per project:status. SYSTEM_MODE (decision 1.6): every item counts,
  // whoever saves.
  private static Map<String, Decimal> bottoms(
    Set<Id> projectIds,
    Set<String> statusKeys
  ) {
    Map<String, Decimal> bottomByColumn = new Map<String, Decimal>();
    for (AggregateResult row : [
      SELECT Project__c project, Status_Key__c status, MAX(Position__c) bottom
      FROM Work_Item__c
      WHERE Project__c IN :projectIds AND Status_Key__c IN :statusKeys
      WITH SYSTEM_MODE
      GROUP BY Project__c, Status_Key__c
    ]) {
      Decimal bottom = (Decimal) row.get('bottom');
      if (bottom != null) {
        bottomByColumn.put(
          row.get('project') + ':' + row.get('status'),
          bottom
        );
      }
    }
    return bottomByColumn;
  }
}
