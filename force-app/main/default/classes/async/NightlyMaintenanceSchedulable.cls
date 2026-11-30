/**
 * @description Nightly maintenance, daily at 00:00 (`0 0 0 * * ?`, the scheduling user's
 * time zone): purge old technical logs ({@link LogPurgeBatch}) and re-apply the
 * workspace-group sharing ({@link SharingRecalcBatch}). Schedule it once with
 * {@link #scheduleDaily()} (scripts/apex/schedule-jobs.apex).
 */
public with sharing class NightlyMaintenanceSchedulable implements Schedulable {
  /** @description Name of the scheduled job. */
  public static final String JOB_NAME = 'PMIMP Nightly Maintenance';
  /** @description Every day at midnight. */
  public static final String CRON = '0 0 0 * * ?';

  /**
   * @description Starts the maintenance batches.
   * @param context schedulable context
   */
  public void execute(SchedulableContext context) {
    Database.executeBatch(new LogPurgeBatch(), LogPurgeBatch.SCOPE_SIZE);
    Database.executeBatch(
      new SharingRecalcBatch(SharingRecalcBatch.FIRST_OBJECT),
      SharingRecalcBatch.SCOPE_SIZE
    );
  }

  /**
   * @description Schedules the job unless it is already scheduled.
   * @return the CronTrigger ID (existing or new)
   */
  public static Id scheduleDaily() {
    List<CronTrigger> existing = [
      SELECT Id
      FROM CronTrigger
      WHERE CronJobDetail.Name = :JOB_NAME
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (!existing.isEmpty()) {
      return existing[0].Id;
    }
    return System.schedule(JOB_NAME, CRON, new NightlyMaintenanceSchedulable());
  }
}
