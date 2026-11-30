/**
 * @description Work item use cases of the item modal and the REST API: read one item with
 * its subtasks, create (item or subtask), edit, archive (with a preview of how many
 * subtasks go with it), and the assignee choices of a project. Moves are in
 * {@link WorkItemService}.
 *
 * Owners, Admins and Members may change items; Viewers may only read. Input passes
 * Security.stripInaccessible and is saved in USER_MODE, so the trigger still enforces the
 * domain rules (rule 1) and their [CODE] errors come back as {@link PmimpException}.
 */
public with sharing class WorkItemEditService {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkItemEditService instance {
    get {
      if (instance == null) {
        instance = new WorkItemEditService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description One item with its description and active subtasks.
   * @param itemId item
   * @return the detail
   * @throws NotFoundException if the caller can't see the item
   */
  public WorkItemDetailDto getDetail(Id itemId) {
    Work_Item__c item = requireItem(itemId);
    WorkItemDetailDto detail = new WorkItemDetailDto();
    detail.item = WorkItemDto.fromRecord(item);
    detail.description = [
      SELECT Description__c
      FROM Work_Item__c
      WHERE Id = :itemId
      WITH USER_MODE
    ]
    .Description__c;
    for (
      Work_Item__c subtask : WorkItemSelector.instance.selectActiveSubtasks(
        itemId
      )
    ) {
      detail.subtasks.add(WorkItemDto.fromRecord(subtask));
    }
    String role = PermissionService.instance.getRoles(
        new Set<Id>{ item.Workspace__c }
      )
      .get(item.Workspace__c);
    detail.canEdit =
      PermissionService.EDITOR_ROLES.contains(role) && !item.Is_Archived__c;
    return detail;
  }

  /**
   * @description Creates an item, or a subtask when parentId is set (it takes the parent's
   * project).
   * @param input title, project or parent, fields, reopen confirmation
   * @return the new item
   * @throws NotFoundException if the caller can't see the project or parent
   * @throws ForbiddenException for Viewers
   * @throws PmimpException VALIDATION, INVALID_PARENT, PARENT_ARCHIVED,
   * CONFIRMATION_REQUIRED, READ_ONLY_CONTAINER... from the trigger
   */
  public WorkItemDto create(ItemInput input) {
    if (input == null || (input.projectId == null && input.parentId == null)) {
      throw (ValidationException) new ValidationException(
          Label.PMIMP_Error_WorkItem_Project_Required
        )
        .withField('projectId');
    }
    Id projectId = input.projectId;
    if (input.parentId != null && projectId == null) {
      projectId = requireItem(input.parentId).Project__c;
    }
    requireEditor(workspaceOf(projectId));
    Work_Item__c item = new Work_Item__c(
      Project__c = projectId,
      Parent__c = input.parentId
    );
    applyInput(item, input);
    item = (Work_Item__c) Security.stripInaccessible(
        AccessType.CREATABLE,
        new List<Work_Item__c>{ item }
      )
      .getRecords()[0];
    save(item, input.confirmParentReopen == true);
    return reload(item.Id);
  }

  /**
   * @description Edits an item's fields (not its project, parent, key or position).
   * @param input id, lastModifiedAt, fields, reopen confirmation
   * @return the saved item
   * @throws NotFoundException if the caller can't see the item
   * @throws ForbiddenException for Viewers
   * @throws ConflictException when the item changed since the client loaded it
   * @throws PmimpException INVALID_TRANSITION, OPEN_SUBTASKS, VALIDATION... from the trigger
   */
  public WorkItemDto updateItem(ItemInput input) {
    Work_Item__c item = requireItem(input?.id);
    requireEditor(item.Workspace__c);
    if (
      input.lastModifiedAt != null &&
      input.lastModifiedAt != item.LastModifiedDate
    ) {
      throw (ConflictException) new ConflictException(
          Label.PMIMP_Error_Item_Changed
        )
        .withDetails(
          new Map<String, Object>{ 'lastModifiedAt' => item.LastModifiedDate }
        );
    }
    Work_Item__c changes = new Work_Item__c(Id = item.Id);
    applyInput(changes, input);
    changes = (Work_Item__c) Security.stripInaccessible(
        AccessType.UPDATABLE,
        new List<Work_Item__c>{ changes }
      )
      .getRecords()[0];
    save(changes, input.confirmParentReopen == true);
    return reload(item.Id);
  }

  /**
   * @description How many active subtasks archiving this item would archive too.
   * @param itemId item
   * @return number of active subtasks
   * @throws NotFoundException if the caller can't see the item
   * @throws ForbiddenException for Viewers
   */
  public Integer previewArchive(Id itemId) {
    Work_Item__c item = requireItem(itemId);
    requireEditor(item.Workspace__c);
    return activeSubtaskCount(itemId);
  }

  /**
   * @description Archives an item; the trigger archives its active subtasks.
   * @param itemId item
   * @return number of subtasks archived with it
   * @throws NotFoundException if the caller can't see the item
   * @throws ForbiddenException for Viewers
   */
  public Integer archive(Id itemId) {
    Work_Item__c item = requireItem(itemId);
    requireEditor(item.Workspace__c);
    Integer subtasks = activeSubtaskCount(itemId);
    save(new Work_Item__c(Id = itemId, Is_Archived__c = true), false);
    return subtasks;
  }

  /**
   * @description Restores an archived item; the trigger restores the subtasks archived with
   * it and refuses a subtask whose parent is still archived (PARENT_ARCHIVED).
   * @param input id and confirmParentReopen (reopening a DONE parent)
   * @return the restored item
   * @throws NotFoundException if the caller can't see the item
   * @throws ForbiddenException for Viewers
   */
  public WorkItemDto restore(ItemInput input) {
    Work_Item__c item = requireItem(input?.id);
    requireEditor(item.Workspace__c);
    save(
      new Work_Item__c(Id = item.Id, Is_Archived__c = false),
      input.confirmParentReopen == true
    );
    return reload(item.Id);
  }

  /**
   * @description Who may be assigned items of a project: its workspace's active members.
   * @param projectId project
   * @return members by name
   * @throws NotFoundException if the caller can't see the project
   */
  public List<MemberDto> getAssignees(Id projectId) {
    List<MemberDto> members = new List<MemberDto>();
    for (
      Workspace_Member__c member : WorkspaceMemberSelector.instance.selectActiveByWorkspace(
        workspaceOf(projectId)
      )
    ) {
      members.add(MemberDto.fromRecord(member));
    }
    return members;
  }

  private static void applyInput(Work_Item__c item, ItemInput input) {
    item.Title__c = input.title;
    item.Description__c = input.description;
    item.Priority__c = input.priority;
    item.Assignee__c = input.assigneeId;
    item.Due_At__c = input.dueAt;
    if (String.isNotBlank(input.statusKey)) {
      item.Status_Key__c = input.statusKey;
    }
  }

  private static Integer activeSubtaskCount(Id itemId) {
    return [
      SELECT COUNT()
      FROM Work_Item__c
      WHERE Parent__c = :itemId AND Is_Archived__c = FALSE
      WITH USER_MODE
    ];
  }

  private static Work_Item__c requireItem(Id itemId) {
    List<Work_Item__c> items = itemId == null
      ? new List<Work_Item__c>()
      : WorkItemSelector.instance.selectById(new Set<Id>{ itemId });
    if (items.isEmpty()) {
      throw (NotFoundException) new NotFoundException(
          Label.PMIMP_Error_Item_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'itemId' => itemId });
    }
    return items[0];
  }

  private static Id workspaceOf(Id projectId) {
    List<Project__c> projects = [
      SELECT Workspace__c
      FROM Project__c
      WHERE Id = :projectId
      WITH USER_MODE
    ];
    if (projects.isEmpty()) {
      throw (NotFoundException) new NotFoundException(
          Label.PMIMP_Error_Workflow_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'projectId' => projectId });
    }
    return projects[0].Workspace__c;
  }

  private static void requireEditor(Id workspaceId) {
    PermissionService.instance.requireRole(
      new Set<Id>{ workspaceId },
      PermissionService.EDITOR_ROLES
    );
  }

  private static WorkItemDto reload(Id itemId) {
    return WorkItemDto.fromRecord(
      WorkItemSelector.instance.selectById(new Set<Id>{ itemId })[0]
    );
  }

  // USER_MODE save: the trigger validates; the caller's reopen confirmation goes with it.
  private static void save(Work_Item__c item, Boolean confirmParentReopen) {
    ParentReopen.confirmed = confirmParentReopen;
    try {
      Database.upsert(item, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    } finally {
      ParentReopen.confirmed = false;
    }
  }
}
