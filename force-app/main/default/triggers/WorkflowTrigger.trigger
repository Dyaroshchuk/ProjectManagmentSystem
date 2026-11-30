trigger WorkflowTrigger on Workflow__c(
  before insert,
  before update,
  after insert,
  after update
) {
  TriggerDispatcher.run(new WorkflowTriggerHandler());
}
