/**
 * @description Reads Work_Item__c records the user can see (USER_MODE), in board order:
 * Position__c, then Id. Archived items are never returned.
 */
public with sharing class WorkItemSelector extends SelectorBase {
  /** @description Selector instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkItemSelector instance {
    get {
      if (instance == null) {
        instance = new WorkItemSelector();
      }
      return instance;
    }
    private set;
  }

  /** @description Which items of a project to read; null fields don't filter. */
  public class Criteria {
    /** @description Project (required). */
    public Id projectId;
    /** @description Only this status. */
    public String statusKey;
    /** @description Only items of this assignee. */
    public Id assigneeId;
    /** @description DONE-category items only when completed at or after this time. */
    public Datetime doneSince;
    /** @description Keyset cursor: only items after this position... */
    public Decimal afterPosition;
    /** @description ...and, at the same position, after this ID. */
    public Id afterId;
  }

  protected override Schema.SObjectType getSObjectType() {
    return Work_Item__c.SObjectType;
  }

  protected override List<Schema.SObjectField> getFields() {
    return new List<Schema.SObjectField>{
      Work_Item__c.Name,
      Work_Item__c.Title__c,
      Work_Item__c.Project__c,
      Work_Item__c.Workspace__c,
      Work_Item__c.Is_Archived__c,
      Work_Item__c.Status_Key__c,
      Work_Item__c.Status_Category__c,
      Work_Item__c.Position__c,
      Work_Item__c.Priority__c,
      Work_Item__c.Assignee__c,
      Work_Item__c.Due_At__c,
      Work_Item__c.Completed_At__c,
      Work_Item__c.Parent__c,
      Work_Item__c.LastModifiedDate
    };
  }

  protected override List<String> getRelationshipFields() {
    return new List<String>{
      'Assignee__r.Name',
      'Parent__r.Name',
      'Parent__r.Title__c'
    };
  }

  protected override String getOrderBy() {
    return 'Position__c ASC NULLS LAST, Id ASC';
  }

  /**
   * @description Items by ID (archived ones included).
   * @param itemIds item IDs
   * @return visible items
   */
  public List<Work_Item__c> selectById(Set<Id> itemIds) {
    return (List<Work_Item__c>) selectSObjectsById(itemIds);
  }

  /**
   * @description Active (not archived) subtasks of a parent, in board order.
   * @param parentId parent item
   * @return subtasks
   */
  public List<Work_Item__c> selectActiveSubtasks(Id parentId) {
    return (List<Work_Item__c>) query(
      'Parent__c = :parentId AND Is_Archived__c = FALSE',
      new Map<String, Object>{ 'parentId' => parentId }
    );
  }

  /**
   * @description Items in board order.
   * @param criteria project, status, filters and cursor
   * @param rowLimit maximum rows
   * @return items
   */
  public List<Work_Item__c> selectPage(Criteria criteria, Integer rowLimit) {
    Map<String, Object> binds = new Map<String, Object>();
    return (List<Work_Item__c>) query(
      whereClause(criteria, binds),
      binds,
      rowLimit
    );
  }

  /**
   * @description Number of items per status (the cursor is ignored).
   * @param criteria project and filters
   * @return count by status key
   */
  public Map<String, Integer> countByStatus(Criteria criteria) {
    Map<String, Object> binds = new Map<String, Object>();
    Map<String, Integer> counts = new Map<String, Integer>();
    for (
      AggregateResult row : (List<AggregateResult>) Database.queryWithBinds(
        'SELECT Status_Key__c statusKey, COUNT(Id) itemCount FROM Work_Item__c WHERE ' +
          whereClause(criteria, binds) +
          ' GROUP BY Status_Key__c',
        binds,
        getAccessLevel()
      )
    ) {
      counts.put((String) row.get('statusKey'), (Integer) row.get('itemCount'));
    }
    return counts;
  }

  // Static condition text with bind references only (rule 5).
  private static String whereClause(
    Criteria criteria,
    Map<String, Object> binds
  ) {
    List<String> conditions = new List<String>{
      'Project__c = :projectId',
      'Is_Archived__c = FALSE'
    };
    binds.put('projectId', criteria.projectId);
    if (criteria.statusKey != null) {
      conditions.add('Status_Key__c = :statusKey');
      binds.put('statusKey', criteria.statusKey);
    }
    if (criteria.assigneeId != null) {
      conditions.add('Assignee__c = :assigneeId');
      binds.put('assigneeId', criteria.assigneeId);
    }
    if (criteria.doneSince != null) {
      conditions.add(
        '(Status_Category__c != \'DONE\' OR Completed_At__c >= :doneSince)'
      );
      binds.put('doneSince', criteria.doneSince);
    }
    if (criteria.afterId != null) {
      conditions.add(
        '(Position__c > :afterPosition OR (Position__c = :afterPosition AND Id > :afterId))'
      );
      binds.put('afterPosition', criteria.afterPosition);
      binds.put('afterId', criteria.afterId);
    }
    return String.join(conditions, ' AND ');
  }
}
