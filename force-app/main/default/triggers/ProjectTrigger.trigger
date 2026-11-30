trigger ProjectTrigger on Project__c(
  before insert,
  before update,
  after insert
) {
  TriggerDispatcher.run(new ProjectTriggerHandler());
}
