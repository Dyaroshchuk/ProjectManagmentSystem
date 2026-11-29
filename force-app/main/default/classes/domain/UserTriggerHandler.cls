/**
 * @description PMIMP reaction to User changes: a deactivated user is treated as removed
 * from every workspace ({@link MemberRemovalQueueable}).
 */
public with sharing class UserTriggerHandler extends TriggerHandler {
  /**
   * @description Starts member removal for users that were just deactivated.
   * @param newMap updated users
   * @param oldMap previous versions
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    Set<Id> deactivated = new Set<Id>();
    for (User u : (List<User>) newMap.values()) {
      if (!u.IsActive && ((User) oldMap.get(u.Id)).IsActive) {
        deactivated.add(u.Id);
      }
    }
    if (!deactivated.isEmpty()) {
      MemberRemovalQueueable.start(deactivated);
    }
  }
}
