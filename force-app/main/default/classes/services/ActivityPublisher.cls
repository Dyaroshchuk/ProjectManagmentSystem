/**
 * @description Publishes the activity-log changes of a save as Activity_Event__e (Publish
 * After Commit, so a rolled-back save logs nothing). Called by the triggers of the tracked
 * objects after insert and update; one event per trigger run, split into chunks so a
 * payload stays under the 131,072-character field. Logging never blocks the save: when
 * publishing fails it logs a Warn and {@link ActivityLogFallbackQueueable} writes the rows
 * directly.
 */
public with sharing class ActivityPublisher {
  /** @description Largest payload per event (the field holds 131,072 characters). */
  @TestVisible
  private static Integer maxPayloadLength = 100000;

  /** @description Makes publishing fail; tests only (a real failure can't be forced). */
  @TestVisible
  private static Boolean simulatePublishFailure = false;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static ActivityPublisher instance {
    get {
      if (instance == null) {
        instance = new ActivityPublisher();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Tracks and publishes the changes of a trigger run.
   * @param records records after the save
   * @param oldMap records before the save; null for an insert
   */
  public void publishChanges(List<SObject> records, Map<Id, SObject> oldMap) {
    publish(
      ActivityEnvelope.ofCurrentSave(
        ActivityTracker.instance.track(records, oldMap)
      )
    );
  }

  /**
   * @description Publishes an envelope as one or more events.
   * @param envelope changes with who and when
   * @return false when publishing failed (logged; the fallback writes the rows)
   */
  public Boolean publish(ActivityEnvelope envelope) {
    if (envelope.changes.isEmpty()) {
      return true;
    }
    List<Activity_Event__e> events = new List<Activity_Event__e>();
    for (List<ActivityTracker.Change> chunk : chunks(envelope.changes)) {
      events.add(
        new Activity_Event__e(
          Payload__c = JSON.serialize(chunk, true),
          Transaction_Id__c = envelope.transactionId,
          Actor_Id__c = envelope.actorId,
          Occurred_At__c = envelope.occurredAt
        )
      );
    }
    String failure = simulatePublishFailure
      ? 'Simulated publish failure'
      : null;
    List<Database.SaveResult> results = simulatePublishFailure
      ? new List<Database.SaveResult>()
      : EventBus.publish(events);
    for (Database.SaveResult result : results) {
      if (failure == null && !result.isSuccess()) {
        failure = result.getErrors()[0].getMessage();
      }
    }
    if (failure == null) {
      return true;
    }
    Logger.warn(
        'ActivityPublisher.publish',
        'Activity event not published; writing the log directly: ' + failure
      )
      .withContext(envelope.transactionId);
    Logger.flush();
    ActivityLogFallbackQueueable.start(envelope);
    return false;
  }

  // Groups of changes whose JSON stays under maxPayloadLength.
  private static List<List<ActivityTracker.Change>> chunks(
    List<ActivityTracker.Change> changes
  ) {
    List<List<ActivityTracker.Change>> chunks = new List<List<ActivityTracker.Change>>();
    List<ActivityTracker.Change> current = new List<ActivityTracker.Change>();
    Integer length = 2;
    for (ActivityTracker.Change change : changes) {
      Integer size = JSON.serialize(change, true).length() + 1;
      if (!current.isEmpty() && length + size > maxPayloadLength) {
        chunks.add(current);
        current = new List<ActivityTracker.Change>();
        length = 2;
      }
      current.add(change);
      length += size;
    }
    chunks.add(current);
    return chunks;
  }
}
