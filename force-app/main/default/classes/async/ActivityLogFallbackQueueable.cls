/**
 * @description Writes activity-log rows directly when Activity_Event__e could not be
 * published (e.g. the hourly event allocation is used up), so the log stays complete. Same
 * rows and keys as the event subscriber ({@link ActivityLogWriter}); failures are logged.
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
public with sharing class ActivityLogFallbackQueueable implements Queueable {
  private final List<ActivityEnvelope> envelopes;

  /**
   * @description Job for some envelopes.
   * @param envelopes changes with who and when
   */
  public ActivityLogFallbackQueueable(List<ActivityEnvelope> envelopes) {
    this.envelopes = envelopes;
  }

  /**
   * @description Writes the rows; a failure is logged as Error and rethrown.
   * @param context queueable context
   */
  public void execute(QueueableContext context) {
    try {
      ActivityLogWriter.instance.write(envelopes);
    } catch (Exception e) {
      List<String> transactionIds = new List<String>();
      for (ActivityEnvelope envelope : envelopes) {
        transactionIds.add(envelope.transactionId);
      }
      Logger.error('ActivityLogFallbackQueueable.execute', e)
        .withContext(transactionIds);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Queues writing an envelope's rows.
   * @param envelope changes with who and when
   */
  public static void start(ActivityEnvelope envelope) {
    AsyncJobs.enqueue(
      new ActivityLogFallbackQueueable(new List<ActivityEnvelope>{ envelope }),
      'ActivityLogFallbackQueueable.start',
      envelope.transactionId
    );
  }
}
