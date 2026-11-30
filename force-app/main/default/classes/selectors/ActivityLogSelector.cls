/**
 * @description Reads Activity_Log__c rows the user can see (USER_MODE: Viewers and up of
 * the workspace get Read through sharing), newest first.
 */
public with sharing class ActivityLogSelector extends SelectorBase {
  /** @description Selector instance; tests may replace it with a stub. */
  @TestVisible
  public static ActivityLogSelector instance {
    get {
      if (instance == null) {
        instance = new ActivityLogSelector();
      }
      return instance;
    }
    private set;
  }

  protected override Schema.SObjectType getSObjectType() {
    return Activity_Log__c.SObjectType;
  }

  protected override List<Schema.SObjectField> getFields() {
    return new List<Schema.SObjectField>{
      Activity_Log__c.Action__c,
      Activity_Log__c.Field_Name__c,
      Activity_Log__c.Old_Value__c,
      Activity_Log__c.New_Value__c,
      Activity_Log__c.Actor__c,
      Activity_Log__c.Occurred_At__c,
      Activity_Log__c.Transaction_Id__c,
      Activity_Log__c.Project__c
    };
  }

  protected override List<String> getRelationshipFields() {
    return new List<String>{ 'Actor__r.Name' };
  }

  protected override String getOrderBy() {
    return 'Occurred_At__c DESC, Name DESC';
  }

  /**
   * @description One page of a work item's history.
   * @param workItemId work item
   * @param rowLimit rows to read
   * @param offset rows to skip (at most 2,000)
   * @return rows, newest first
   */
  public List<Activity_Log__c> selectByWorkItem(
    Id workItemId,
    Integer rowLimit,
    Integer offset
  ) {
    return (List<Activity_Log__c>) Database.queryWithBinds(
      buildQuery('Work_Item__c = :workItemId') +
      ' LIMIT :rowLimit OFFSET :offset',
      new Map<String, Object>{
        'workItemId' => workItemId,
        'rowLimit' => rowLimit,
        'offset' => offset
      },
      getAccessLevel()
    );
  }
}
