trigger ActivityEventTrigger on Activity_Event__e(after insert) {
  TriggerDispatcher.run(new ActivityEventTriggerHandler());
}
