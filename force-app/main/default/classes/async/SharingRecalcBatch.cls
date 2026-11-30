/**
 * @description Re-applies the workspace-group shares (Apex sharing reason
 * Workspace_Access) of Work_Item__c, then of Activity_Log__c (chained), so a share lost to
 * an error or a manual change comes back overnight. Inserting a share that already exists
 * changes nothing, so the batch is safe to run every night.
 */
public with sharing class SharingRecalcBatch implements Database.Batchable<SObject> {
  /** @description Object of the first pass. */
  public static final String FIRST_OBJECT = 'Work_Item__c';
  /** @description Records per execute. */
  public static final Integer SCOPE_SIZE = 200;

  // Object => next object in the chain and the access per group suffix.
  private static final Map<String, String> NEXT_OBJECT = new Map<String, String>{
    'Work_Item__c' => 'Activity_Log__c'
  };
  private static final Map<String, Map<String, String>> ACCESS = new Map<String, Map<String, String>>{
    'Work_Item__c' => SharingService.WORK_ITEM_ACCESS,
    'Activity_Log__c' => SharingService.ACTIVITY_LOG_ACCESS
  };

  private final String objectName;

  /**
   * @description Pass over one object.
   * @param objectName Work_Item__c or Activity_Log__c
   */
  public SharingRecalcBatch(String objectName) {
    if (!ACCESS.containsKey(objectName)) {
      throw new IllegalArgumentException(
        'Not a workspace-shared object: ' + objectName
      );
    }
    this.objectName = objectName;
  }

  /**
   * @description Records of the object that belong to a workspace.
   * @param context batch context
   * @return query locator
   */
  public Database.QueryLocator start(Database.BatchableContext context) {
    // objectName is one of the ACCESS keys (checked in the constructor), never user input.
    return Database.getQueryLocator(
      'SELECT Id, Workspace__c FROM ' +
        objectName +
        ' WHERE Workspace__c != NULL',
      System.AccessLevel.SYSTEM_MODE
    );
  }

  /**
   * @description Shares one chunk with its workspace groups.
   * @param context batch context
   * @param scope records with Workspace__c
   */
  public void execute(Database.BatchableContext context, List<SObject> scope) {
    SharingService.instance.shareWithWorkspaceGroups(
      scope,
      ACCESS.get(objectName)
    );
  }

  /**
   * @description Starts the next object's pass.
   * @param context batch context
   */
  public void finish(Database.BatchableContext context) {
    String next = NEXT_OBJECT.get(objectName);
    if (next != null && !Test.isRunningTest()) {
      Database.executeBatch(new SharingRecalcBatch(next), SCOPE_SIZE);
    }
  }
}
