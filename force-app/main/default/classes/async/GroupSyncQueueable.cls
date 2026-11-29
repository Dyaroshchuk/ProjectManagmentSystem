/**
 * @description Sets up workspace groups asynchronously, in two chained jobs so that setup
 * objects (Group, GroupMember) and non-setup objects (Workspace__c, Workspace__Share) are
 * never written in the same transaction (mixed DML):
 * <ol>
 *   <li>CREATE_GROUPS: groups, nesting, members by role ({@link SharingService#createWorkspaceGroups}).</li>
 *   <li>APPLY_GROUPS: group IDs on the workspace and the workspace shares
 *       ({@link SharingService#applyWorkspaceGroups}).</li>
 * </ol>
 * One job handles any number of workspaces (bulk: 200 per trigger chunk).
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
// No Finalizer: execute() logs failures itself (Log_Event__e survives the rollback).
public with sharing class GroupSyncQueueable implements Queueable {
  /** @description Step of the setup. */
  public enum Phase {
    CREATE_GROUPS,
    APPLY_GROUPS
  }

  /**
   * Tests can't chain queueables, so the next job is kept here instead of enqueued and the
   * test runs it explicitly.
   */
  @TestVisible
  private static GroupSyncQueueable chainedJob;

  private final Set<Id> workspaceIds;
  private final Phase currentPhase;
  private final Map<Id, SharingService.WorkspaceGroups> groupsByWorkspace;

  /**
   * @description First step for new workspaces.
   * @param workspaceIds workspaces to set up
   */
  public GroupSyncQueueable(Set<Id> workspaceIds) {
    this(workspaceIds, Phase.CREATE_GROUPS, null);
  }

  private GroupSyncQueueable(
    Set<Id> workspaceIds,
    Phase phase,
    Map<Id, SharingService.WorkspaceGroups> groupsByWorkspace
  ) {
    this.workspaceIds = workspaceIds;
    this.currentPhase = phase;
    this.groupsByWorkspace = groupsByWorkspace;
  }

  /**
   * @description Step the job runs.
   * @return phase
   */
  public Phase getPhase() {
    return currentPhase;
  }

  /**
   * @description Runs the step; failures are logged (and survive the rollback) and rethrown
   * so the job shows as failed.
   * @param context queueable context
   */
  public void execute(QueueableContext context) {
    try {
      if (currentPhase == GroupSyncQueueable.Phase.CREATE_GROUPS) {
        Map<Id, SharingService.WorkspaceGroups> groups = SharingService.instance.createWorkspaceGroups(
          workspaceIds
        );
        enqueue(
          new GroupSyncQueueable(
            workspaceIds,
            GroupSyncQueueable.Phase.APPLY_GROUPS,
            groups
          )
        );
      } else {
        SharingService.instance.applyWorkspaceGroups(groupsByWorkspace);
      }
    } catch (Exception e) {
      Logger.error('GroupSyncQueueable.' + currentPhase, e)
        .withContext(workspaceIds);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Enqueues a job (in tests: keeps it in {@code chainedJob}).
   * @param job job to run next
   */
  @TestVisible
  private static void enqueue(GroupSyncQueueable job) {
    if (Test.isRunningTest() && System.isQueueable()) {
      chainedJob = job;
      return;
    }
    System.enqueueJob(job);
  }

  /**
   * @description Starts group setup for new workspaces, unless the transaction has no
   * queueable allowance left (then the failure is logged for the nightly recalculation).
   * @param workspaceIds new workspaces
   */
  public static void start(Set<Id> workspaceIds) {
    if (workspaceIds == null || workspaceIds.isEmpty()) {
      return;
    }
    if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
      Logger.error(
          'GroupSyncQueueable.start',
          'No queueable allowance left; groups not created.'
        )
        .withContext(workspaceIds);
      Logger.flush();
      return;
    }
    enqueue(new GroupSyncQueueable(workspaceIds));
  }
}
