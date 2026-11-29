/**
 * @description Group and sharing maintenance, asynchronous because Group/GroupMember are
 * setup objects and can't be written in the same transaction as business records (mixed
 * DML). Three steps:
 * <ul>
 *   <li>CREATE_GROUPS (new workspaces): groups, nesting, members by role; then chains</li>
 *   <li>APPLY_GROUPS: group IDs on the workspace and the workspace shares</li>
 *   <li>SYNC_MEMBERS (member added, role or status changed): GroupMember rows of those members</li>
 * </ul>
 * One job handles any number of records (bulk: 200 per trigger chunk).
 * No Finalizer: execute() logs failures itself (Log_Event__e survives the rollback).
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
public with sharing class GroupSyncQueueable implements Queueable {
  /** @description Step of the setup. */
  public enum Phase {
    CREATE_GROUPS,
    APPLY_GROUPS,
    SYNC_MEMBERS
  }

  // Tests can't chain queueables: the next job is kept here and the test runs it.
  @TestVisible
  private static GroupSyncQueueable chainedJob;

  private final Set<Id> recordIds;
  private final Phase currentPhase;
  private final Map<Id, WorkspaceGroups> groupsByWorkspace;

  /**
   * @description First step for new workspaces.
   * @param workspaceIds workspaces to set up
   */
  public GroupSyncQueueable(Set<Id> workspaceIds) {
    this(workspaceIds, Phase.CREATE_GROUPS, null);
  }

  private GroupSyncQueueable(
    Set<Id> recordIds,
    Phase phase,
    Map<Id, WorkspaceGroups> groupsByWorkspace
  ) {
    this.recordIds = recordIds;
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
      switch on currentPhase {
        when CREATE_GROUPS {
          Map<Id, WorkspaceGroups> groups = SharingService.instance.createWorkspaceGroups(
            recordIds
          );
          enqueue(
            new GroupSyncQueueable(
              recordIds,
              GroupSyncQueueable.Phase.APPLY_GROUPS,
              groups
            )
          );
        }
        when APPLY_GROUPS {
          SharingService.instance.applyWorkspaceGroups(groupsByWorkspace);
        }
        when SYNC_MEMBERS {
          SharingService.instance.syncMemberGroups(recordIds);
        }
      }
    } catch (Exception e) {
      Logger.error('GroupSyncQueueable.' + currentPhase, e)
        .withContext(recordIds);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Starts group setup for new workspaces.
   * @param workspaceIds new workspaces
   */
  public static void start(Set<Id> workspaceIds) {
    startJob(workspaceIds, Phase.CREATE_GROUPS, 'GroupSyncQueueable.start');
  }

  /**
   * @description Starts the group membership sync for changed members.
   * @param memberIds members whose role, status or user changed
   */
  public static void syncMembers(Set<Id> memberIds) {
    startJob(memberIds, Phase.SYNC_MEMBERS, 'GroupSyncQueueable.syncMembers');
  }

  // Enqueues unless there are no IDs or no queueable allowance left (then logs, for the
  // nightly sharing recalculation).
  private static void startJob(Set<Id> ids, Phase phase, String source) {
    if (ids == null || ids.isEmpty()) {
      return;
    }
    if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
      Logger.error(source, 'No queueable allowance left; groups not synced.')
        .withContext(ids);
      Logger.flush();
      return;
    }
    enqueue(new GroupSyncQueueable(ids, phase, null));
  }

  // Enqueues a job (in a test's queueable: keeps it in chainedJob).
  @TestVisible
  private static void enqueue(GroupSyncQueueable job) {
    if (Test.isRunningTest() && System.isQueueable()) {
      chainedJob = job;
      return;
    }
    System.enqueueJob(job);
  }
}
