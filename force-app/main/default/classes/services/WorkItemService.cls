/**
 * @description Work item use cases. For now: move a card (status and place in one command).
 * Owners, Admins and Members may move; Viewers may not. The Work Item trigger still checks
 * the transition, open subtasks and read-only rules on the save (rule 1); their [CODE]
 * errors come back as {@link PmimpException}.
 */
public with sharing class WorkItemService {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkItemService instance {
    get {
      if (instance == null) {
        instance = new WorkItemService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Moves a card to a status and between two neighbours.
   * @param request item, target status, neighbours, last seen change, reopen confirmation
   * @return the moved item
   * @throws ValidationException without an item
   * @throws NotFoundException if the caller can't see the item
   * @throws ForbiddenException for Viewers
   * @throws ConflictException when the item changed since the client loaded it, or the
   * neighbours aren't adjacent in the target column any more
   * @throws PmimpException INVALID_TRANSITION, OPEN_SUBTASKS, CONFIRMATION_REQUIRED,
   * READ_ONLY_CONTAINER... from the trigger
   */
  public WorkItemDto move(MoveRequest request) {
    if (request == null || request.itemId == null) {
      throw (ValidationException) new ValidationException(
          Label.PMIMP_Error_Move_Request_Invalid
        )
        .withField('itemId');
    }
    Map<Id, Work_Item__c> items = load(request);
    Work_Item__c item = items.get(request.itemId);
    if (item == null) {
      throw (NotFoundException) new NotFoundException(
          Label.PMIMP_Error_Item_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'itemId' => request.itemId });
    }
    PermissionService.instance.requireRole(
      new Set<Id>{ item.Workspace__c },
      PermissionService.EDITOR_ROLES
    );
    requireUnchanged(item, request.lastModifiedAt);
    PositionService.Slot slot = slot(item, request, items);
    PositionService.Placement placement = PositionService.instance.place(slot);
    save(
      new Work_Item__c(
        Id = item.Id,
        Status_Key__c = slot.statusKey,
        Position__c = placement.position
      ),
      request.confirmParentReopen == true
    );
    if (placement.needsRebalance) {
      PositionRebalanceQueueable.start(item.Project__c, slot.statusKey);
    }
    return WorkItemDto.fromRecord(
      WorkItemSelector.instance.selectById(new Set<Id>{ item.Id })[0]
    );
  }

  // The item and its neighbours, visible to the caller.
  private static Map<Id, Work_Item__c> load(MoveRequest request) {
    Set<Id> ids = new Set<Id>{ request.itemId };
    if (request.afterItemId != null) {
      ids.add(request.afterItemId);
    }
    if (request.beforeItemId != null) {
      ids.add(request.beforeItemId);
    }
    return new Map<Id, Work_Item__c>(WorkItemSelector.instance.selectById(ids));
  }

  private static void requireUnchanged(Work_Item__c item, Datetime seen) {
    if (seen != null && seen != item.LastModifiedDate) {
      throw (ConflictException) new ConflictException(
          Label.PMIMP_Error_Item_Changed
        )
        .withDetails(
          new Map<String, Object>{ 'lastModifiedAt' => item.LastModifiedDate }
        );
    }
  }

  private static PositionService.Slot slot(
    Work_Item__c item,
    MoveRequest request,
    Map<Id, Work_Item__c> items
  ) {
    PositionService.Slot slot = new PositionService.Slot();
    slot.projectId = item.Project__c;
    slot.statusKey = String.isBlank(request.statusKey)
      ? item.Status_Key__c
      : request.statusKey;
    slot.movingId = item.Id;
    slot.after = neighbour(request.afterItemId, items, slot);
    slot.before = neighbour(request.beforeItemId, items, slot);
    return slot;
  }

  // A neighbour must be visible, active, another item, and in the target column.
  private static Work_Item__c neighbour(
    Id neighbourId,
    Map<Id, Work_Item__c> items,
    PositionService.Slot slot
  ) {
    if (neighbourId == null) {
      return null;
    }
    Work_Item__c neighbour = items.get(neighbourId);
    if (
      neighbour == null ||
      neighbourId == slot.movingId ||
      neighbour.Is_Archived__c ||
      neighbour.Project__c != slot.projectId ||
      !slot.statusKey.equals(neighbour.Status_Key__c)
    ) {
      throw (ConflictException) new ConflictException(
          Label.PMIMP_Error_Board_Stale
        )
        .withField('position');
    }
    return neighbour;
  }

  // User-mode save: the trigger validates the move; the caller's reopen confirmation goes
  // with it.
  private static void save(Work_Item__c change, Boolean confirmParentReopen) {
    ParentReopen.confirmed = confirmParentReopen;
    try {
      Database.update(change, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    } finally {
      ParentReopen.confirmed = false;
    }
  }
}
