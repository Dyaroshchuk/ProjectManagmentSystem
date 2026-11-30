/**
 * @description Makes activity-log values readable: status keys -> the project's workflow
 * labels, user IDs -> names, work item IDs -> keys, field API names -> labels; date-time
 * fields are marked "datetime" so clients format them in the user's time zone.
 */
public with sharing class ActivityValues {
  private static final String STATUS_FIELD = 'Status_Key__c';

  /**
   * @description DTOs of rows of one project's items.
   * @param rows activity-log rows
   * @param projectId the items' project (for status labels)
   * @return DTOs in row order
   */
  public static List<ActivityDto> readable(
    List<Activity_Log__c> rows,
    Id projectId
  ) {
    Readable readable = new Readable(
      namesOf(rows),
      WorkflowDefinitions.forProjects(new Set<Id>{ projectId }).get(projectId)
    );
    List<ActivityDto> entries = new List<ActivityDto>();
    for (Activity_Log__c row : rows) {
      ActivityDto entry = new ActivityDto();
      entry.id = row.Id;
      entry.action = row.Action__c;
      entry.fieldName = row.Field_Name__c;
      entry.actorId = row.Actor__c;
      entry.actorName = row.Actor__r?.Name;
      entry.occurredAt = row.Occurred_At__c;
      entry.transactionId = row.Transaction_Id__c;
      Schema.DescribeFieldResult field = describe(row.Field_Name__c);
      entry.fieldLabel = field?.getLabel();
      if (field?.getType() == Schema.DisplayType.DATETIME) {
        entry.valueType = 'datetime';
      }
      entry.oldValue = readable.display(row.Old_Value__c, row.Field_Name__c);
      entry.newValue = readable.display(row.New_Value__c, row.Field_Name__c);
      entries.add(entry);
    }
    return entries;
  }

  // Names of the users and keys of the items that values refer to (two queries at most).
  private static Map<String, String> namesOf(List<Activity_Log__c> rows) {
    Set<Id> userIds = new Set<Id>();
    Set<Id> itemIds = new Set<Id>();
    for (Activity_Log__c row : rows) {
      for (
        String value : new List<String>{ row.Old_Value__c, row.New_Value__c }
      ) {
        collect(value, userIds, itemIds);
      }
    }
    Map<String, String> names = new Map<String, String>();
    if (!userIds.isEmpty()) {
      for (User u : [
        SELECT Id, Name
        FROM User
        WHERE Id IN :userIds
        WITH USER_MODE
      ]) {
        names.put(u.Id, u.Name);
      }
    }
    if (!itemIds.isEmpty()) {
      for (Work_Item__c item : [
        SELECT Id, Name
        FROM Work_Item__c
        WHERE Id IN :itemIds
        WITH USER_MODE
      ]) {
        names.put(item.Id, item.Name);
      }
    }
    return names;
  }

  private static void collect(String value, Set<Id> userIds, Set<Id> itemIds) {
    if (value == null || (value.length() != 15 && value.length() != 18)) {
      return;
    }
    try {
      Id recordId = Id.valueOf(value);
      Schema.SObjectType type = recordId.getSObjectType();
      if (type == User.SObjectType) {
        userIds.add(recordId);
      } else if (type == Work_Item__c.SObjectType) {
        itemIds.add(recordId);
      }
    } catch (StringException e) {
      return; // not an ID
    }
  }

  private static Schema.DescribeFieldResult describe(String fieldName) {
    if (fieldName == null) {
      return null;
    }
    Schema.SObjectField field = Work_Item__c.SObjectType.getDescribe(
        SObjectDescribeOptions.DEFERRED
      )
      .fields.getMap()
      .get(fieldName);
    return field?.getDescribe();
  }

  // Turns one stored value into what a person reads.
  private class Readable {
    private final Map<String, String> names;
    private final WorkflowDefinition definition;

    Readable(Map<String, String> names, WorkflowDefinition definition) {
      this.names = names;
      this.definition = definition;
    }

    String display(String value, String fieldName) {
      if (value == null) {
        return null;
      }
      if (fieldName == STATUS_FIELD && definition?.getStatus(value) != null) {
        return definition.getStatus(value).label;
      }
      return names.containsKey(value) ? names.get(value) : value;
    }
  }
}
