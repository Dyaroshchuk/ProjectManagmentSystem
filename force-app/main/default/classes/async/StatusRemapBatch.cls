/**
 * @description Moves a project's items after a workflow change: items on a removed status
 * get the mapped status, items on a resynced status are saved unchanged so the Work Item
 * trigger re-derives their category. WorkflowService runs the same {@link #remap} in the
 * request when few items are affected and this batch when many are. Runs as the user who
 * saved the workflow (USER_MODE); failed rows are logged and the rest are kept.
 */
public with sharing class StatusRemapBatch implements Database.Batchable<SObject> {
  private final Id projectId;
  private final Map<String, String> newKeyByOldKey;
  private final Set<String> keys;

  /**
   * @description Remap job for one project.
   * @param projectId project
   * @param newKeyByOldKey new status per removed status
   * @param keys every status whose items are saved (removed and resynced)
   */
  public StatusRemapBatch(
    Id projectId,
    Map<String, String> newKeyByOldKey,
    Set<String> keys
  ) {
    this.projectId = projectId;
    this.newKeyByOldKey = newKeyByOldKey;
    this.keys = keys;
  }

  /**
   * @description Items on the affected statuses.
   * @param context batch context
   * @return query locator
   */
  public Database.QueryLocator start(Database.BatchableContext context) {
    return Database.getQueryLocatorWithBinds(
      'SELECT Id, Status_Key__c FROM Work_Item__c ' +
      'WHERE Project__c = :projectId AND Status_Key__c IN :keys',
      new Map<String, Object>{ 'projectId' => projectId, 'keys' => keys },
      System.AccessLevel.USER_MODE
    );
  }

  /**
   * @description Saves one chunk; failures are logged.
   * @param context batch context
   * @param scope items
   */
  public void execute(
    Database.BatchableContext context,
    List<Work_Item__c> scope
  ) {
    List<Database.SaveResult> results = Database.update(
      remap(scope),
      false,
      System.AccessLevel.USER_MODE
    );
    for (Integer i = 0; i < results.size(); i++) {
      if (!results[i].isSuccess()) {
        Logger.error(
            'StatusRemapBatch.execute',
            results[i].getErrors()[0].getMessage()
          )
          .withRecordId(scope[i].Id);
      }
    }
    Logger.flush();
  }

  /**
   * @description Nothing to finish; failures were logged per chunk.
   * @param context batch context
   */
  @SuppressWarnings('PMD.EmptyStatementBlock')
  public void finish(Database.BatchableContext context) {
  }

  /**
   * @description Updates to save for these items: the mapped status for removed ones, the
   * same status for resynced ones.
   * @param items items with Id and Status_Key__c
   * @return records to update
   */
  public List<Work_Item__c> remap(List<Work_Item__c> items) {
    List<Work_Item__c> updates = new List<Work_Item__c>();
    for (Work_Item__c item : items) {
      String newKey = newKeyByOldKey.get(item.Status_Key__c);
      updates.add(
        new Work_Item__c(
          Id = item.Id,
          Status_Key__c = newKey == null ? item.Status_Key__c : newKey
        )
      );
    }
    return updates;
  }
}
