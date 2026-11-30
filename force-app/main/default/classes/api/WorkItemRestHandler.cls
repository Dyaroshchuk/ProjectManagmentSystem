/**
 * @description /v1/work-items: list (cursor), create, read by ID or key, patch, move,
 * assign, archive (with ?preview=true), restore and activity. PATCH and assign change only
 * the properties the body contains; send lastModifiedAt to fail with 409 CONFLICT when
 * the item changed since you read it.
 */
public with sharing class WorkItemRestHandler implements PmimpRestHandler {
  private static final String ITEM_PATH = '/work-items/{id}';
  private static final Set<String> ASSIGN_PROPERTIES = new Set<String>{
    'assigneeId',
    'lastModifiedAt',
    'confirmParentReopen'
  };

  /**
   * @description Routes of this resource.
   * @return routes
   */
  public List<RestRoute> routes() {
    return new List<RestRoute>{
      new RestRoute('GET', '/work-items', 'list'),
      new RestRoute('POST', '/work-items', 'create'),
      new RestRoute('GET', ITEM_PATH, 'get'),
      new RestRoute('PATCH', ITEM_PATH, 'patch'),
      new RestRoute('POST', ITEM_PATH + '/move', 'move'),
      new RestRoute('POST', ITEM_PATH + '/assign', 'assign'),
      new RestRoute('POST', ITEM_PATH + '/archive', 'archive'),
      new RestRoute('POST', ITEM_PATH + '/restore', 'restore'),
      new RestRoute('GET', ITEM_PATH + '/activity', 'activity')
    };
  }

  /**
   * @description Runs one action.
   * @param action action of the matched route
   * @param call the request
   * @return response DTO
   */
  public Object handle(String action, RestCall call) {
    switch on action {
      when 'list' {
        return listItems(call);
      }
      when 'create' {
        call.status = 201;
        return WorkItemEditService.instance.create(
          (ItemInput) call.bodyAs(ItemInput.class)
        );
      }
      when 'get' {
        return WorkItemEditService.instance.getDetail(itemId(call));
      }
      when 'patch' {
        return patch(itemId(call), call.bodyMap());
      }
      when 'assign' {
        Map<String, Object> body = call.bodyMapOrEmpty();
        Map<String, Object> changes = new Map<String, Object>();
        for (String name : ASSIGN_PROPERTIES) {
          changes.put(name, body.get(name)); // no assigneeId = unassign
        }
        return patch(itemId(call), changes);
      }
      when else {
        return itemAction(action, call);
      }
    }
  }

  private static Object itemAction(String action, RestCall call) {
    Id itemId = itemId(call);
    switch on action {
      when 'move' {
        MoveRequest request = (MoveRequest) call.bodyAs(MoveRequest.class);
        request.itemId = itemId;
        return WorkItemService.instance.move(request);
      }
      when 'archive' {
        if (call.queryBoolean('preview') == true) {
          return ArchiveResultDto.preview(
            WorkItemEditService.instance.previewArchive(itemId)
          );
        }
        return ArchiveResultDto.archived(
          WorkItemEditService.instance.archive(itemId)
        );
      }
      when 'restore' {
        ItemInput input = (ItemInput) RestJson.convert(
          call.bodyMapOrEmpty(),
          ItemInput.class
        );
        input.id = itemId;
        return WorkItemEditService.instance.restore(input);
      }
      when else {
        return ActivityService.instance.getItemActivity(
          itemId,
          call.queryInteger('limit'),
          call.queryInteger('offset')
        );
      }
    }
  }

  private static BoardPageDto listItems(RestCall call) {
    BoardPageRequest request = new BoardPageRequest();
    request.projectId = call.queryId('projectId');
    request.statusKey = call.queryParam('statusKey');
    request.cursor = call.queryParam('cursor');
    request.pageSize = call.queryInteger('limit');
    request.filters = ProjectRestHandler.filtersOf(call);
    return BoardService.instance.loadMore(request);
  }

  // PATCH semantics on top of the modal's full update: current values + the body's.
  private static WorkItemDto patch(Id itemId, Map<String, Object> changes) {
    WorkItemDetailDto current = WorkItemEditService.instance.getDetail(itemId);
    Map<String, Object> values = new Map<String, Object>{
      'title' => current.item.title,
      'description' => current.description,
      'statusKey' => current.item.statusKey,
      'priority' => current.item.priority,
      'assigneeId' => current.item.assigneeId,
      'dueAt' => current.item.dueAt
    };
    values.putAll(changes);
    values.put('id', itemId);
    return WorkItemEditService.instance.updateItem(
      (ItemInput) RestJson.convert(values, ItemInput.class)
    );
  }

  private static Id itemId(RestCall call) {
    return WorkItemKeys.resolve(call.pathParam('id'));
  }
}
