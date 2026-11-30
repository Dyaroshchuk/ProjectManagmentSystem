// PMIMP scheduled jobs. Run once per org (rerunnable: an existing job is kept):
//   sf apex run -o pmimp -f scripts/apex/schedule-jobs.apex
Id jobId = NightlyMaintenanceSchedulable.scheduleDaily();
System.debug(LoggingLevel.ERROR, 'PMIMP nightly maintenance job: ' + jobId);
