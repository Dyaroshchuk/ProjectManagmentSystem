/**
 * @description Writes activity-log rows: upsert on Unique_Key__c
 * (TransactionId:RecordId:Field, so a retried event changes nothing) and Read access for
 * the workspace's Viewers group (which contains Editors and Admins). Used by the event
 * subscriber and by the fallback when publishing fails. System mode: logging must be
 * complete whoever saved (it runs as the Automated Process user).
 */
public with sharing class ActivityLogWriter {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static ActivityLogWriter instance {
    get {
      if (instance == null) {
        instance = new ActivityLogWriter();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Upserts the rows of these envelopes and shares them.
   * @param envelopes changes with who and when
   * @return the rows
   */
  public List<Activity_Log__c> write(List<ActivityEnvelope> envelopes) {
    Map<String, Activity_Log__c> rowsByKey = new Map<String, Activity_Log__c>();
    for (ActivityEnvelope envelope : envelopes) {
      for (ActivityTracker.Change change : envelope.changes) {
        Activity_Log__c row = toRow(change, envelope);
        rowsByKey.put(row.Unique_Key__c, row);
      }
    }
    List<Activity_Log__c> rows = rowsByKey.values();
    if (rows.isEmpty()) {
      return rows;
    }
    Database.upsert(
      rows,
      Activity_Log__c.Unique_Key__c,
      true,
      System.AccessLevel.SYSTEM_MODE
    );
    SharingService.instance.shareWithWorkspaceGroups(
      rows,
      SharingService.ACTIVITY_LOG_ACCESS
    );
    return rows;
  }

  private static Activity_Log__c toRow(
    ActivityTracker.Change change,
    ActivityEnvelope envelope
  ) {
    return new Activity_Log__c(
      Unique_Key__c = (envelope.transactionId +
        ':' +
        change.recordId +
        ':' +
        (change.fieldName == null ? change.action : change.fieldName))
        .left(255),
      Transaction_Id__c = envelope.transactionId?.left(64),
      Actor__c = envelope.actorId,
      Occurred_At__c = envelope.occurredAt,
      Object_Type__c = change.objectType,
      Record_Id__c = change.recordId,
      Workspace__c = change.workspaceId,
      Project__c = change.projectId,
      Work_Item__c = change.workItemId,
      Action__c = change.action,
      Field_Name__c = change.fieldName,
      Old_Value__c = change.oldValue,
      New_Value__c = change.newValue
    );
  }
}
