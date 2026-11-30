/**
 * @description Request checks of {@link WorkItemBulkService}: a new item needs a project
 * or a visible parent, a change needs a visible item listed once and unchanged since the
 * client saw it, and the caller must be an editor. Errors carry the request's rowIndex.
 */
public with sharing class WorkItemRequestChecks {
  /** @description One requested change of an existing item. */
  public class ItemChange {
    /** @description The changed fields (Id is set once the item is found). */
    public final Work_Item__c record = new Work_Item__c();
    /** @description Item to change. */
    public final Id itemId;
    /** @description lastModifiedAt the client saw, or null. */
    public final Datetime seen;
    /** @description Position in the request list. */
    public final Integer rowIndex;
    /** @description True when the request confirms a parent reopen. */
    public Boolean confirmed = false;

    /**
     * @description A change.
     * @param itemId item to change
     * @param seen lastModifiedAt the client saw, or null
     * @param rowIndex position in the request list
     */
    public ItemChange(Id itemId, Datetime seen, Integer rowIndex) {
      this.itemId = itemId;
      this.seen = seen;
      this.rowIndex = rowIndex;
    }
  }

  /**
   * @description The item a change names: visible, listed once, unchanged since seen.
   * @param change the change
   * @param items visible items by ID
   * @param seenIds items already listed in this call (updated)
   * @return the item
   */
  public static Work_Item__c requireChangeable(
    ItemChange change,
    Map<Id, Work_Item__c> items,
    Set<Id> seenIds
  ) {
    if (change.itemId == null || !seenIds.add(change.itemId)) {
      throw rowError(
        new ValidationException(Label.PMIMP_Error_Move_Request_Invalid),
        'itemId',
        change.rowIndex
      );
    }
    Work_Item__c item = items.get(change.itemId);
    if (item == null) {
      throw rowError(
        new NotFoundException(Label.PMIMP_Error_Item_Not_Found),
        'itemId',
        change.rowIndex
      );
    }
    if (change.seen != null && change.seen != item.LastModifiedDate) {
      throw rowError(
        new ConflictException(Label.PMIMP_Error_Item_Changed),
        'lastModifiedAt',
        change.rowIndex
      );
    }
    return item;
  }

  /**
   * @description A new item from an input: needs a project or a visible parent (a subtask
   * takes the parent's project).
   * @param input the input
   * @param parents visible parents by ID
   * @param rowIndex position in the request list
   * @return the record to insert
   */
  public static Work_Item__c newItem(
    ItemInput input,
    Map<Id, Work_Item__c> parents,
    Integer rowIndex
  ) {
    if (input == null || (input.projectId == null && input.parentId == null)) {
      throw rowError(
        new ValidationException(Label.PMIMP_Error_WorkItem_Project_Required),
        'projectId',
        rowIndex
      );
    }
    Id projectId = input.projectId;
    if (input.parentId != null) {
      Work_Item__c parent = parents.get(input.parentId);
      if (parent == null) {
        throw rowError(
          new NotFoundException(Label.PMIMP_Error_Item_Not_Found),
          'parentId',
          rowIndex
        );
      }
      projectId = projectId == null ? parent.Project__c : projectId;
    }
    Work_Item__c item = new Work_Item__c(
      Project__c = projectId,
      Parent__c = input.parentId
    );
    WorkItemBulkService.applyInput(item, input);
    return item;
  }

  /**
   * @description Every project must be visible, and the caller an editor (Owner, Admin,
   * Member) in all their workspaces.
   * @param records new items with Project__c
   */
  public static void requireEditorOfProjects(List<Work_Item__c> records) {
    Set<Id> projectIds = new Set<Id>();
    for (Work_Item__c record : records) {
      projectIds.add(record.Project__c);
    }
    Map<Id, Project__c> projects = new Map<Id, Project__c>(
      [
        SELECT Id, Workspace__c
        FROM Project__c
        WHERE Id IN :projectIds
        WITH USER_MODE
      ]
    );
    Set<Id> workspaceIds = new Set<Id>();
    for (Integer i = 0; i < records.size(); i++) {
      Project__c project = projects.get(records[i].Project__c);
      if (project == null) {
        throw rowError(
          new NotFoundException(Label.PMIMP_Error_Workflow_Not_Found),
          'projectId',
          i
        );
      }
      workspaceIds.add(project.Workspace__c);
    }
    PermissionService.instance.requireRole(
      workspaceIds,
      PermissionService.EDITOR_ROLES
    );
  }

  /**
   * @description Marks an error with the field and request row it is about.
   * @param e the error
   * @param field input field
   * @param rowIndex position in the request list
   * @return the same error
   */
  public static PmimpException rowError(
    PmimpException e,
    String field,
    Integer rowIndex
  ) {
    return e.withField(field)
      .withDetails(new Map<String, Object>{ 'rowIndex' => rowIndex });
  }
}
