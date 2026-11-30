/**
 * @description Work item keys: {@code <Key_Prefix__c>-<n>}, e.g. PRJ-123, numbered per
 * project without gaps or duplicates under concurrency.
 *
 * Locks the projects ({@code FOR UPDATE}), reserves one block of numbers per project for
 * the whole insert, and stores the last number in Project__c.Last_Item_Number__c. A lock
 * timeout is retried once, then reported as CONFLICT.
 *
 * {@code without sharing} (rule 5, decision 1.7): a Member may add items but can only
 * read the project, and no permission set grants access to the counter. If the insert
 * fails, the counter update rolls back with it, so numbers aren't lost.
 */
public without sharing class KeyService {
  /** @description Simulated lock timeouts left; tests only (a real one can't be forced). */
  @TestVisible
  private static Integer simulatedLockTimeouts = 0;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static KeyService instance {
    get {
      if (instance == null) {
        instance = new KeyService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Assigns Name, Item_Number__c and Unique_Key__c (WorkspaceId:KEY) to new
   * items, in list order per project. Items without a project are skipped (the validator
   * rejects them). Called from the Work Item trigger before insert.
   * @param items new items
   * @throws ConflictException when the projects stay locked after one retry
   */
  public void assignKeys(List<Work_Item__c> items) {
    Map<Id, List<Work_Item__c>> itemsByProject = new Map<Id, List<Work_Item__c>>();
    for (Work_Item__c item : items) {
      if (item.Project__c != null) {
        if (!itemsByProject.containsKey(item.Project__c)) {
          itemsByProject.put(item.Project__c, new List<Work_Item__c>());
        }
        itemsByProject.get(item.Project__c).add(item);
      }
    }
    if (itemsByProject.isEmpty()) {
      return;
    }
    List<Project__c> projects = lockWithRetry(itemsByProject.keySet());
    for (Project__c project : projects) {
      Long next = project.Last_Item_Number__c == null
        ? 1
        : project.Last_Item_Number__c.longValue() + 1;
      for (Work_Item__c item : itemsByProject.get(project.Id)) {
        item.Item_Number__c = next;
        item.Name = project.Key_Prefix__c + '-' + next;
        item.Unique_Key__c = project.Workspace__c + ':' + item.Name;
        next++;
      }
      project.Last_Item_Number__c = next - 1;
    }
    Database.update(projects, System.AccessLevel.SYSTEM_MODE);
  }

  private static List<Project__c> lockWithRetry(Set<Id> projectIds) {
    try {
      return lock(projectIds);
    } catch (QueryException e) {
      if (!isLockTimeout(e)) {
        throw e;
      }
    }
    try {
      return lock(projectIds);
    } catch (QueryException e) {
      if (!isLockTimeout(e)) {
        throw e;
      }
      throw (ConflictException) new ConflictException(
          Label.PMIMP_Error_Key_Locked
        )
        .withDetails(
          new Map<String, Object>{ 'projectIds' => new List<Id>(projectIds) }
        );
    }
  }

  private static List<Project__c> lock(Set<Id> projectIds) {
    if (simulatedLockTimeouts > 0) {
      simulatedLockTimeouts--;
      throw new QueryException('UNABLE_TO_LOCK_ROW (simulated in a test)');
    }
    return [
      SELECT Id, Key_Prefix__c, Last_Item_Number__c, Workspace__c
      FROM Project__c
      WHERE Id IN :projectIds
      WITH SYSTEM_MODE
      FOR UPDATE
    ];
  }

  // A FOR UPDATE that waited too long: "Record Currently Unavailable" / UNABLE_TO_LOCK_ROW.
  private static Boolean isLockTimeout(QueryException e) {
    String message = e.getMessage() == null ? '' : e.getMessage();
    return message.contains('UNABLE_TO_LOCK_ROW') ||
      message.contains('Record Currently Unavailable');
  }
}
