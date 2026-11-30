/**
 * @description Writes activity-log rows: upsert on Unique_Key__c
 * (TransactionId:RecordId:Field, so a retried event changes nothing) and Read access for
 * the workspace's Viewers group (which contains Editors and Admins). Used by the event
 * subscriber and by the fallback when publishing fails. Rows are saved one by one: a row
 * that can't be written (its item was deleted, or the other path already wrote it) is
 * skipped and logged once as Warn instead of failing the rest. System mode: logging must be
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
   * @return the rows written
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
    List<Database.UpsertResult> results = Database.upsert(
      rows,
      Activity_Log__c.Unique_Key__c,
      false,
      System.AccessLevel.SYSTEM_MODE
    );
    List<Activity_Log__c> saved = new List<Activity_Log__c>();
    List<String> problems = new List<String>();
    for (Integer i = 0; i < results.size(); i++) {
      if (results[i].isSuccess()) {
        saved.add(rows[i]);
      } else {
        problems.add(
          rows[i].Unique_Key__c + ': ' + results[i].getErrors()[0].getMessage()
        );
      }
    }
    if (!problems.isEmpty()) {
      Logger.warn(
          'ActivityLogWriter.write',
          problems.size() + ' activity row(s) not written'
        )
        .withContext(problems);
      Logger.flush();
    }
    SharingService.instance.shareWithWorkspaceGroups(
      saved,
      SharingService.ACTIVITY_LOG_ACCESS
    );
    return saved;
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
