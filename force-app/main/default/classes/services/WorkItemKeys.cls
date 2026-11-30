/**
 * @description Finds the work item an API path names: a record ID or a key such as PRJ-12.
 * Keys are unique per workspace only, so a key the caller sees in two workspaces is
 * ambiguous (VALIDATION, details.itemIds); the client then uses the ID.
 */
public with sharing class WorkItemKeys {
  /**
   * @description The item ID for an ID or key.
   * @param idOrKey record ID or key (any case)
   * @return the item ID
   * @throws NotFoundException if the caller can't see such an item
   * @throws ValidationException when the key is ambiguous
   */
  public static Id resolve(String idOrKey) {
    if (
      idOrKey instanceof Id &&
      Id.valueOf(idOrKey).getSObjectType() == Work_Item__c.SObjectType
    ) {
      return Id.valueOf(idOrKey);
    }
    String key = idOrKey == null ? '' : idOrKey.trim().toUpperCase();
    List<Work_Item__c> items = [
      SELECT Id
      FROM Work_Item__c
      WHERE Name = :key
      WITH USER_MODE
      LIMIT 2
    ];
    if (items.isEmpty()) {
      throw (NotFoundException) new NotFoundException(
          Label.PMIMP_Error_Item_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'key' => key });
    }
    if (items.size() > 1) {
      throw (ValidationException) new ValidationException(
          String.format(
            Label.PMIMP_Error_Api_Ambiguous_Key,
            new List<Object>{ key }
          )
        )
        .withDetails(
          new Map<String, Object>{
            'itemIds' => new List<Id>{ items[0].Id, items[1].Id }
          }
        );
    }
    return items[0].Id;
  }
}
