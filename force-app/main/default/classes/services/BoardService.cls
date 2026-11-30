/**
 * @description The Kanban board of a project, for LWC and the REST API (rule 4): every
 * workflow column in order with its first items, item counts and a cursor for the rest.
 *
 * Queries: the workflow, the project, one grouped count, then one page query per status
 * (5–15 per workflow). All USER_MODE, so the caller sees only what sharing allows. DONE
 * columns only show items completed in the last 14 days; archived items never show.
 */
public with sharing class BoardService {
  /** @description Items per column when the caller doesn't say. */
  public static final Integer DEFAULT_PAGE_SIZE = 50;
  /** @description Upper bound on items per column. */
  public static final Integer MAX_PAGE_SIZE = 200;
  /** @description DONE columns show items completed in this many days. */
  public static final Integer DONE_DAYS = 14;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static BoardService instance {
    get {
      if (instance == null) {
        instance = new BoardService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description The board of a project.
   * @param projectId project
   * @param filters assignee / my items, may be null
   * @param pageSize items per column (default 50, at most 200)
   * @return the board
   * @throws NotFoundException if the caller can't see the project
   */
  public BoardDto getBoard(
    Id projectId,
    BoardFilters filters,
    Integer pageSize
  ) {
    WorkflowDto workflow = WorkflowService.instance.getWorkflow(projectId);
    Project__c project = [
      SELECT Name, Is_Archived__c, Workspace__r.Is_Archived__c
      FROM Project__c
      WHERE Id = :projectId
      WITH USER_MODE
    ];
    BoardDto board = new BoardDto();
    board.projectId = projectId;
    board.projectName = project.Name;
    board.readOnly =
      project.Is_Archived__c || project.Workspace__r.Is_Archived__c == true;
    board.workflowVersion = workflow.version;

    WorkItemSelector.Criteria criteria = criteria(projectId, filters);
    Map<String, Integer> counts = WorkItemSelector.instance.countByStatus(
      criteria
    );
    Integer size = clampPageSize(pageSize);
    for (
      WorkflowDefinition.Status status : workflow.definition.orderedStatuses()
    ) {
      BoardColumnDto column = column(status, criteria, size);
      column.totalCount = counts.containsKey(status.key)
        ? counts.get(status.key)
        : 0;
      board.columns.add(column);
    }
    return board;
  }

  /**
   * @description The next items of one column.
   * @param request project, status, filters, cursor, page size
   * @return the page
   * @throws ValidationException for a missing project/status or an invalid cursor
   */
  public BoardPageDto loadMore(BoardPageRequest request) {
    if (
      request == null ||
      request.projectId == null ||
      String.isBlank(request.statusKey)
    ) {
      throw (ValidationException) new ValidationException(
          Label.PMIMP_Error_Board_Request_Invalid
        )
        .withField('statusKey');
    }
    WorkItemSelector.Criteria criteria = criteria(
      request.projectId,
      request.filters
    );
    criteria.statusKey = request.statusKey;
    BoardCursor.applyTo(criteria, request.cursor);
    ColumnPage page = readPage(criteria, clampPageSize(request.pageSize));
    BoardPageDto dto = new BoardPageDto();
    dto.items = page.items;
    dto.hasMore = page.hasMore;
    dto.nextCursor = page.nextCursor;
    return dto;
  }

  private static BoardColumnDto column(
    WorkflowDefinition.Status status,
    WorkItemSelector.Criteria base,
    Integer pageSize
  ) {
    WorkItemSelector.Criteria criteria = base.clone();
    criteria.statusKey = status.key;
    ColumnPage page = readPage(criteria, pageSize);
    BoardColumnDto column = new BoardColumnDto();
    column.statusKey = status.key;
    column.label = status.label;
    column.category = status.category;
    column.color = status.color;
    column.items = page.items;
    column.hasMore = page.hasMore;
    column.nextCursor = page.nextCursor;
    return column;
  }

  // Reads one row more than asked to know whether more follow.
  private static ColumnPage readPage(
    WorkItemSelector.Criteria criteria,
    Integer pageSize
  ) {
    List<Work_Item__c> rows = WorkItemSelector.instance.selectPage(
      criteria,
      pageSize + 1
    );
    ColumnPage page = new ColumnPage();
    page.hasMore = rows.size() > pageSize;
    for (Integer i = 0; i < Math.min(rows.size(), pageSize); i++) {
      page.items.add(WorkItemDto.fromRecord(rows[i]));
    }
    if (page.hasMore) {
      page.nextCursor = BoardCursor.encode(rows[pageSize - 1]);
    }
    return page;
  }

  private static WorkItemSelector.Criteria criteria(
    Id projectId,
    BoardFilters filters
  ) {
    WorkItemSelector.Criteria criteria = new WorkItemSelector.Criteria();
    criteria.projectId = projectId;
    criteria.doneSince = Datetime.now().addDays(-DONE_DAYS);
    if (filters?.mineOnly == true) {
      criteria.assigneeId = UserInfo.getUserId();
    } else {
      criteria.assigneeId = filters?.assigneeId;
    }
    return criteria;
  }

  private static Integer clampPageSize(Integer pageSize) {
    if (pageSize == null || pageSize < 1) {
      return DEFAULT_PAGE_SIZE;
    }
    return Math.min(pageSize, MAX_PAGE_SIZE);
  }

  private class ColumnPage {
    List<WorkItemDto> items = new List<WorkItemDto>();
    Boolean hasMore = false;
    String nextCursor;
  }
}
