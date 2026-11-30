/**
 * @description One activity-log entry as the timeline and the API show it, with values made
 * readable (status labels, user names, item keys). Datetimes are UTC.
 */
public with sharing class ActivityDto {
  /** @description Row ID. */
  @AuraEnabled
  public Id id;
  /** @description Created, Updated, Status_Changed, Moved, Assigned, Archived, Restored. */
  @AuraEnabled
  public String action;
  /** @description Changed field API name, or null. */
  @AuraEnabled
  public String fieldName;
  /** @description Changed field label, or null. */
  @AuraEnabled
  public String fieldLabel;
  /** @description Readable value before. */
  @AuraEnabled
  public String oldValue;
  /** @description Readable value after. */
  @AuraEnabled
  public String newValue;
  /** @description "datetime" when the values are ISO 8601 date-times, else "text". */
  @AuraEnabled
  public String valueType = 'text';
  /** @description Who. */
  @AuraEnabled
  public Id actorId;
  /** @description Who, by name. */
  @AuraEnabled
  public String actorName;
  /** @description When (UTC). */
  @AuraEnabled
  public Datetime occurredAt;
  /** @description Changes of one save share it. */
  @AuraEnabled
  public String transactionId;
}
