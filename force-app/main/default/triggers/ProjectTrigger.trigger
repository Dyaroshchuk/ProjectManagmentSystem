trigger ProjectTrigger on Project__c(
  before insert,
  before update,
  after insert,
  after update
) {
  TriggerDispatcher.run(new ProjectTriggerHandler());
}
