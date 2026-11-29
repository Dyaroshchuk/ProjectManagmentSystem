/**
 * @description Removes deactivated users from every workspace. Asynchronous because the
 * User update that starts it is setup DML and memberships are not (mixed DML). Owner
 * memberships are kept and logged as a warning: an admin must transfer ownership.
 * Removing the memberships starts the group sync and the record ownership transfer.
 * No Finalizer: execute() logs failures itself (Log_Event__e survives the rollback).
 */
@SuppressWarnings('PMD.QueueableWithoutFinalizer')
public with sharing class MemberRemovalQueueable implements Queueable {
  private final Set<Id> userIds;

  /**
   * @description Job for deactivated users.
   * @param userIds deactivated users
   */
  public MemberRemovalQueueable(Set<Id> userIds) {
    this.userIds = userIds;
  }

  /**
   * @description Removes the memberships; warns about kept Owner memberships.
   * @param context queueable context
   */
  public void execute(QueueableContext context) {
    try {
      List<Workspace_Member__c> keptOwners = OwnershipService.instance.removeMembershipsOfUsers(
        userIds
      );
      if (!keptOwners.isEmpty()) {
        Logger.warn(
            'MemberRemovalQueueable.execute',
            'Deactivated user still owns workspaces; transfer ownership to remove them.'
          )
          .withContext(keptOwners);
      }
      Logger.flush();
    } catch (Exception e) {
      Logger.error('MemberRemovalQueueable.execute', e).withContext(userIds);
      Logger.flush();
      throw e;
    }
  }

  /**
   * @description Starts the removal for deactivated users that are workspace members.
   * @param userIds deactivated users
   */
  public static void start(Set<Id> userIds) {
    Set<Id> members = OwnershipService.instance.usersWithActiveMemberships(
      userIds
    );
    if (!members.isEmpty()) {
      AsyncJobs.enqueue(
        new MemberRemovalQueueable(members),
        'MemberRemovalQueueable.start',
        members
      );
    }
  }
}
