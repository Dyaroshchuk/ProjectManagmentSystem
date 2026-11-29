/**
 * @description One way to enqueue PMIMP queueables: checks the queueable allowance (logs
 * instead of failing the caller when it is used up), and in tests keeps jobs that would be
 * chained from a running queueable (Apex tests can't chain) so the test can run them.
 */
public with sharing class AsyncJobs {
  @TestVisible
  private static List<Queueable> chained = new List<Queueable>();

  /**
   * @description Enqueues a job, unless the transaction has no queueable allowance left.
   * @param job job to run
   * @param source Class.method for the log entry when it can't be enqueued
   * @param context IDs or other context for that log entry
   * @return true if the job was enqueued (or kept for the test)
   */
  public static Boolean enqueue(Queueable job, String source, Object context) {
    if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
      Logger.error(source, 'No queueable allowance left; job not enqueued.')
        .withContext(context);
      Logger.flush();
      return false;
    }
    if (Test.isRunningTest() && System.isQueueable()) {
      chained.add(job);
      return true;
    }
    System.enqueueJob(job);
    return true;
  }

  /**
   * @description Jobs kept for the test since the last call (and forgets them).
   * @return chained jobs in order
   */
  @TestVisible
  private static List<Queueable> takeChained() {
    List<Queueable> jobs = chained;
    chained = new List<Queueable>();
    return jobs;
  }
}
