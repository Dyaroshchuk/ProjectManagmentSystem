/**
 * @description Renumbers one board column 1..n after a move left a gap smaller than
 * {@link PositionService#REBALANCE_GAP}. Runs as the user who moved the card; the
 * renumbering itself is system maintenance (SYSTEM_MODE).
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
public with sharing class PositionRebalanceQueueable implements Queueable {
  private final Id projectId;
  private final String statusKey;

  /**
   * @description Job for one column.
   * @param projectId project
   * @param statusKey column
   */
  public PositionRebalanceQueueable(Id projectId, String statusKey) {
    this.projectId = projectId;
    this.statusKey = statusKey;
  }

  /**
   * @description Renumbers the column; failures are logged.
   * @param context queueable context
   */
  public void execute(QueueableContext context) {
    try {
      PositionService.instance.rebalance(projectId, statusKey);
    } catch (Exception e) {
      Logger.error('PositionRebalanceQueueable.execute', e)
        .withRecordId(projectId)
        .withContext(statusKey);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Queues a renumbering of a column.
   * @param projectId project
   * @param statusKey column
   */
  public static void start(Id projectId, String statusKey) {
    AsyncJobs.enqueue(
      new PositionRebalanceQueueable(projectId, statusKey),
      'PositionRebalanceQueueable.start',
      projectId + ':' + statusKey
    );
  }
}
