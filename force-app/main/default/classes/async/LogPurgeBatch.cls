/**
 * @description Deletes technical logs (Log__c) older than {@link #RETENTION_DAYS} days.
 * Part of the nightly maintenance; failures are logged (and survive: Log events publish
 * immediately).
 */
public with sharing class LogPurgeBatch implements Database.Batchable<SObject> {
  /** @description Days a log row is kept. */
  public static final Integer RETENTION_DAYS = 30;
  /** @description Rows per execute. */
  public static final Integer SCOPE_SIZE = 2000;

  /**
   * @description Logs older than the retention period.
   * @param context batch context
   * @return query locator
   */
  public Database.QueryLocator start(Database.BatchableContext context) {
    Datetime cutoff = Datetime.now().addDays(-RETENTION_DAYS);
    return Database.getQueryLocatorWithBinds(
      'SELECT Id FROM Log__c WHERE Logged_At__c < :cutoff OR (Logged_At__c = NULL AND CreatedDate < :cutoff)',
      new Map<String, Object>{ 'cutoff' => cutoff },
      System.AccessLevel.SYSTEM_MODE
    );
  }

  /**
   * @description Deletes one chunk.
   * @param context batch context
   * @param scope old logs
   */
  public void execute(Database.BatchableContext context, List<Log__c> scope) {
    Database.delete(scope, false, System.AccessLevel.SYSTEM_MODE);
  }

  /**
   * @description Nothing to finish.
   * @param context batch context
   */
  @SuppressWarnings('PMD.EmptyStatementBlock')
  public void finish(Database.BatchableContext context) {
  }
}
