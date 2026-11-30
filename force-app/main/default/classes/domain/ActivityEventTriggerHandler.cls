/**
 * @description Subscriber of Activity_Event__e: writes the Activity_Log__c rows. On
 * success the resume checkpoint moves past the batch; on failure the event bus retries
 * (RetryableException) up to {@link #MAX_RETRIES} times, then the batch is logged as an
 * Error to Log__c and skipped, so one bad batch can't block the log for good.
 */
public with sharing class ActivityEventTriggerHandler extends TriggerHandler {
  /** @description Retries before a batch is given up. */
  public static final Integer MAX_RETRIES = 3;

  /** @description Simulated write failures left; tests only. */
  @TestVisible
  private static Integer simulatedFailures = 0;

  /**
   * @description Writes the rows of the delivered events.
   * @param newMap unused (platform events have no IDs); the events are context.newRecords
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    List<Activity_Event__e> events = (List<Activity_Event__e>) context.newRecords;
    try {
      if (simulatedFailures > 0) {
        simulatedFailures--;
        throw new DmlException('Simulated write failure');
      }
      ActivityLogWriter.instance.write(envelopes(events));
      EventBus.TriggerContext.currentContext()
        .setResumeCheckpoint(events[events.size() - 1].ReplayId);
    } catch (Exception e) {
      Integer retries = EventBus.TriggerContext.currentContext().retries;
      if (retries < MAX_RETRIES) {
        throw new EventBus.RetryableException(e.getMessage());
      }
      Logger.error('ActivityEventTriggerHandler.afterInsert', e)
        .withContext(transactionIds(events));
      Logger.flush();
    }
  }

  private static List<ActivityEnvelope> envelopes(
    List<Activity_Event__e> events
  ) {
    List<ActivityEnvelope> envelopes = new List<ActivityEnvelope>();
    for (Activity_Event__e event : events) {
      ActivityEnvelope envelope = new ActivityEnvelope();
      envelope.transactionId = event.Transaction_Id__c;
      envelope.actorId = String.isBlank(event.Actor_Id__c)
        ? null
        : Id.valueOf(event.Actor_Id__c);
      envelope.occurredAt = event.Occurred_At__c;
      envelope.changes = (List<ActivityTracker.Change>) JSON.deserialize(
        event.Payload__c,
        List<ActivityTracker.Change>.class
      );
      envelopes.add(envelope);
    }
    return envelopes;
  }

  private static List<String> transactionIds(List<Activity_Event__e> events) {
    List<String> ids = new List<String>();
    for (Activity_Event__e event : events) {
      ids.add(event.Transaction_Id__c);
    }
    return ids;
  }
}
