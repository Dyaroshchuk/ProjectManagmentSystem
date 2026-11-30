/**
 * @description Bulk work item use cases for Flow (invocable actions) and the single-item
 * create of the modal and REST API: create items, move them to a status, assign them. One
 * call is one transaction: every request is checked, then all records are saved in one
 * user-mode DML; the first problem fails the whole call with its rowIndex in the details.
 *
 * Bulk moves change the status only; the trigger puts the items at the bottom of their new
 * column (drag and drop with neighbours stays in {@link WorkItemService#move(MoveRequest)}).
 * A parent reopen (CONFIRMATION_REQUIRED) is confirmed only when every request confirms it.
 */
public with sharing class WorkItemBulkService {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkItemBulkService instance {
    get {
      if (instance == null) {
        instance = new WorkItemBulkService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Creates items, or subtasks when parentId is set (they take the parent's
   * project).
   * @param inputs title, project or parent, fields, reopen confirmation per item
   * @return the new items, in request order
   * @throws ValidationException when a request has no project and no parent
   * @throws NotFoundException if the caller can't see a project or parent
   * @throws ForbiddenException for Viewers
   * @throws PmimpException VALIDATION, INVALID_PARENT, PARENT_ARCHIVED,
   * CONFIRMATION_REQUIRED, READ_ONLY_CONTAINER... from the trigger
   */
  public List<WorkItemDto> createItems(List<ItemInput> inputs) {
    if (inputs == null || inputs.isEmpty()) {
      return new List<WorkItemDto>();
    }
    Set<Id> parentIds = new Set<Id>();
    for (ItemInput input : inputs) {
      if (input?.parentId != null) {
        parentIds.add(input.parentId);
      }
    }
    Map<Id, Work_Item__c> parents = visibleItems(parentIds);
    List<Work_Item__c> records = new List<Work_Item__c>();
    List<Boolean> confirmations = new List<Boolean>();
    for (Integer i = 0; i < inputs.size(); i++) {
      records.add(WorkItemRequestChecks.newItem(inputs[i], parents, i));
      confirmations.add(inputs[i].confirmParentReopen == true);
    }
    WorkItemRequestChecks.requireEditorOfProjects(records);
    records = (List<Work_Item__c>) Security.stripInaccessible(
        AccessType.CREATABLE,
        records
      )
      .getRecords();
    save(records, allTrue(confirmations));
    return reload(records);
  }

  /**
   * @description Moves items to a status (bottom of the column).
   * @param requests itemId, statusKey, optional lastModifiedAt and reopen confirmation
   * @return the moved items, in request order
   * @throws ValidationException without an item or status, or for an item listed twice
   * @throws NotFoundException if the caller can't see an item
   * @throws ForbiddenException for Viewers
   * @throws ConflictException when an item changed since lastModifiedAt
   * @throws PmimpException INVALID_TRANSITION, OPEN_SUBTASKS, CONFIRMATION_REQUIRED... from
   * the trigger
   */
  public List<WorkItemDto> moveItems(List<MoveRequest> requests) {
    List<WorkItemRequestChecks.ItemChange> changes = new List<WorkItemRequestChecks.ItemChange>();
    for (Integer i = 0; i < (requests == null ? 0 : requests.size()); i++) {
      MoveRequest request = requests[i];
      if (request == null || String.isBlank(request.statusKey)) {
        throw WorkItemRequestChecks.rowError(
          new ValidationException(Label.PMIMP_Error_Move_Request_Invalid),
          'statusKey',
          i
        );
      }
      WorkItemRequestChecks.ItemChange change = new WorkItemRequestChecks.ItemChange(
        request.itemId,
        request.lastModifiedAt,
        i
      );
      change.record.Status_Key__c = request.statusKey;
      change.confirmed = request.confirmParentReopen == true;
      changes.add(change);
    }
    return apply(changes);
  }

  /**
   * @description Assigns items (a null assigneeId unassigns).
   * @param inputs id, assigneeId, optional lastModifiedAt per item
   * @return the assigned items, in request order
   * @throws ValidationException without an item, or for an item listed twice
   * @throws NotFoundException if the caller can't see an item
   * @throws ForbiddenException for Viewers
   * @throws ConflictException when an item changed since lastModifiedAt
   * @throws PmimpException VALIDATION (assignee not a member)... from the trigger
   */
  public List<WorkItemDto> assignItems(List<ItemInput> inputs) {
    List<WorkItemRequestChecks.ItemChange> changes = new List<WorkItemRequestChecks.ItemChange>();
    for (Integer i = 0; i < (inputs == null ? 0 : inputs.size()); i++) {
      ItemInput input = inputs[i];
      WorkItemRequestChecks.ItemChange change = new WorkItemRequestChecks.ItemChange(
        input?.id,
        input?.lastModifiedAt,
        i
      );
      change.record.Assignee__c = input?.assigneeId;
      changes.add(change);
    }
    return apply(changes);
  }

  /**
   * @description Copies the editable fields of an input onto a record (title, description,
   * priority, assignee, due date; the status when given).
   * @param item record to fill
   * @param input input values
   */
  public static void applyInput(Work_Item__c item, ItemInput input) {
    item.Title__c = input.title;
    item.Description__c = input.description;
    item.Priority__c = input.priority;
    item.Assignee__c = input.assigneeId;
    item.Due_At__c = input.dueAt;
    if (String.isNotBlank(input.statusKey)) {
      item.Status_Key__c = input.statusKey;
    }
  }

  // Checks every change (item visible, listed once, unchanged), then the role, then saves.
  private static List<WorkItemDto> apply(
    List<WorkItemRequestChecks.ItemChange> changes
  ) {
    if (changes.isEmpty()) {
      return new List<WorkItemDto>();
    }
    Set<Id> itemIds = new Set<Id>();
    for (WorkItemRequestChecks.ItemChange change : changes) {
      itemIds.add(change.itemId);
    }
    Map<Id, Work_Item__c> items = visibleItems(itemIds);
    Set<Id> seenIds = new Set<Id>();
    Set<Id> workspaceIds = new Set<Id>();
    List<Work_Item__c> records = new List<Work_Item__c>();
    List<Boolean> confirmations = new List<Boolean>();
    for (Integer i = 0; i < changes.size(); i++) {
      Work_Item__c item = WorkItemRequestChecks.requireChangeable(
        changes[i],
        items,
        seenIds
      );
      workspaceIds.add(item.Workspace__c);
      changes[i].record.Id = item.Id;
      records.add(changes[i].record);
      confirmations.add(changes[i].confirmed);
    }
    PermissionService.instance.requireRole(
      workspaceIds,
      PermissionService.EDITOR_ROLES
    );
    save(records, allTrue(confirmations));
    return reload(records);
  }

  private static Map<Id, Work_Item__c> visibleItems(Set<Id> itemIds) {
    itemIds.remove(null);
    return itemIds.isEmpty()
      ? new Map<Id, Work_Item__c>()
      : new Map<Id, Work_Item__c>(
          WorkItemSelector.instance.selectById(itemIds)
        );
  }

  private static List<WorkItemDto> reload(List<Work_Item__c> records) {
    Map<Id, Work_Item__c> saved = visibleItems(
      new Map<Id, Work_Item__c>(records).keySet().clone()
    );
    List<WorkItemDto> result = new List<WorkItemDto>();
    for (Work_Item__c record : records) {
      result.add(WorkItemDto.fromRecord(saved.get(record.Id)));
    }
    return result;
  }

  private static Boolean allTrue(List<Boolean> flags) {
    return !flags.contains(false);
  }

  // User-mode save: the trigger validates; the reopen confirmation goes with it.
  private static void save(
    List<Work_Item__c> records,
    Boolean confirmParentReopen
  ) {
    ParentReopen.confirmed = confirmParentReopen;
    try {
      Database.upsert(records, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    } finally {
      ParentReopen.confirmed = false;
    }
  }
}
