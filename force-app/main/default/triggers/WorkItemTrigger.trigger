trigger WorkItemTrigger on Work_Item__c(
  before insert,
  before update,
  before delete,
  after insert,
  after update,
  after delete,
  after undelete
) {
  TriggerDispatcher.run(new WorkItemTriggerHandler());
}
