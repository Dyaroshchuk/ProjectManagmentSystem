/**
 * @description The activity-log changes of one save with who and when: the content of one
 * Activity_Event__e (or of one ActivityLogFallbackQueueable).
 */
public with sharing class ActivityEnvelope {
  /** @description Request ID of the save. */
  public String transactionId;
  /** @description User who saved. */
  public Id actorId;
  /** @description When (UTC). */
  public Datetime occurredAt;
  /** @description The changes. */
  public List<ActivityTracker.Change> changes = new List<ActivityTracker.Change>();

  /**
   * @description Envelope of the current save.
   * @param changes changes
   * @return envelope with this request's ID, the current user and now
   */
  public static ActivityEnvelope ofCurrentSave(
    List<ActivityTracker.Change> changes
  ) {
    ActivityEnvelope envelope = new ActivityEnvelope();
    envelope.transactionId = Request.getCurrent().getRequestId();
    envelope.actorId = UserInfo.getUserId();
    envelope.occurredAt = Datetime.now();
    envelope.changes = changes;
    return envelope;
  }
}
