/**
 * @description Moves Work Items owned by removed members to the workspace owner
 * ({@link OwnershipService#reassignOwnedRecords}), one page per job; a full page chains
 * the next job with a cursor, so any volume finishes without hitting DML row limits.
 * No Finalizer: execute() logs failures itself (Log_Event__e survives the rollback).
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
public with sharing class OwnershipTransferQueueable implements Queueable {
  /** @description Work Items per job. */
  @TestVisible
  private static Integer pageSize = 2000;

  private final Set<Id> memberIds;
  private final Id afterId;

  /**
   * @description Job for removed members, starting at the first Work Item.
   * @param memberIds removed members
   */
  public OwnershipTransferQueueable(Set<Id> memberIds) {
    this(memberIds, null);
  }

  private OwnershipTransferQueueable(Set<Id> memberIds, Id afterId) {
    this.memberIds = memberIds;
    this.afterId = afterId;
  }

  /**
   * @description Reassigns one page and chains the next if there may be more.
   * @param context queueable context
   */
  public void execute(QueueableContext context) {
    try {
      Id cursor = OwnershipService.instance.reassignOwnedRecords(
        memberIds,
        pageSize,
        afterId
      );
      if (cursor != null) {
        AsyncJobs.enqueue(
          new OwnershipTransferQueueable(memberIds, cursor),
          'OwnershipTransferQueueable.execute',
          memberIds
        );
      }
    } catch (Exception e) {
      Logger.error('OwnershipTransferQueueable.execute', e)
        .withContext(memberIds);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Starts the transfer for removed members (no-op for none).
   * @param memberIds removed members
   */
  public static void start(Set<Id> memberIds) {
    if (memberIds != null && !memberIds.isEmpty()) {
      AsyncJobs.enqueue(
        new OwnershipTransferQueueable(memberIds),
        'OwnershipTransferQueueable.start',
        memberIds
      );
    }
  }
}
