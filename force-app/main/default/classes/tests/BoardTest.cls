/**
 * BoardService / BoardController: columns in workflow order, counts, paging with cursors,
 * filters, the 14-day DONE window, archived items, access and the query budget.
 * Project BRD (Simple workflow): TODO x5 (+1 archived), IN_PROGRESS x2 (one assigned to the
 * member, one a subtask), DONE x2 (one completed 30 days ago).
 */
@IsTest
private class BoardTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('BrdOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('BrdMember', PmimpTestData.USER);
    PmimpTestData.createUser('BrdOutsider', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Board');
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member')
        }
      );
    }
    PmimpTestData.syncMemberGroups(
      new Map<Id, Workspace_Member__c>(
          [
            SELECT Id
            FROM Workspace_Member__c
            WHERE Workspace__c = :ws.Id
            WITH SYSTEM_MODE
          ]
        )
        .keySet()
    );
    Project__c project = PmimpTestData.createProject(owner, ws.Id, 'BRD');
    List<Work_Item__c> items = PmimpTestData.createItems(
      owner,
      project,
      new List<String>{
        'TODO',
        'TODO',
        'TODO',
        'TODO',
        'TODO',
        'TODO',
        'IN_PROGRESS',
        'DONE',
        'DONE'
      }
    );
    System.runAs(owner) {
      insert new Work_Item__c(
        Title__c = 'Subtask',
        Project__c = project.Id,
        Status_Key__c = 'IN_PROGRESS',
        Parent__c = items[0].Id
      );
      update new List<Work_Item__c>{
        new Work_Item__c(Id = items[5].Id, Is_Archived__c = true),
        new Work_Item__c(Id = items[6].Id, Assignee__c = member.Id)
      };
    }
    // Completed long ago: protected stamp, so written past the trigger.
    BypassService.bypass('WorkItemTriggerHandler');
    Database.update(
      new Work_Item__c(
        Id = items[8].Id,
        Completed_At__c = Datetime.now().addDays(-30)
      ),
      System.AccessLevel.SYSTEM_MODE
    );
    BypassService.clearBypass('WorkItemTriggerHandler');
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId() {
    return [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'BRD'
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  private static BoardDto board(
    String lastName,
    BoardFilters filters,
    Integer pageSize
  ) {
    Id projectId = projectId();
    BoardDto board;
    System.runAs(user(lastName)) {
      board = BoardController.getBoard(projectId, filters, pageSize);
    }
    return board;
  }

  private static Map<String, BoardColumnDto> byKey(BoardDto board) {
    Map<String, BoardColumnDto> columns = new Map<String, BoardColumnDto>();
    for (BoardColumnDto column : board.columns) {
      columns.put(column.statusKey, column);
    }
    return columns;
  }

  private static List<String> keys(List<WorkItemDto> items) {
    List<String> keys = new List<String>();
    for (WorkItemDto item : items) {
      keys.add(item.key);
    }
    return keys;
  }

  // The AuraHandledException message is the ErrorDto JSON (details is free-form, so untyped).
  private static String codeOf(AuraHandledException e) {
    return (String) ((Map<String, Object>) JSON.deserializeUntyped(
        e.getMessage()
      ))
      .get('code');
  }

  @IsTest
  static void columnsFollowTheWorkflowWithCountsAndOrder() {
    BoardDto board = board('BrdMember', null, null);
    Assert.areEqual('Project BRD', board.projectName);
    Assert.isFalse(board.readOnly);
    Assert.areEqual(1, board.workflowVersion);
    List<String> order = new List<String>();
    for (BoardColumnDto column : board.columns) {
      order.add(column.statusKey);
    }
    Assert.areEqual(new List<String>{ 'TODO', 'IN_PROGRESS', 'DONE' }, order);

    Map<String, BoardColumnDto> columns = byKey(board);
    Assert.areEqual('To Do', columns.get('TODO').label);
    Assert.areEqual(
      5,
      columns.get('TODO').totalCount,
      'archived items never show'
    );
    Assert.areEqual(
      new List<String>{ 'BRD-1', 'BRD-2', 'BRD-3', 'BRD-4', 'BRD-5' },
      keys(columns.get('TODO').items),
      'by position'
    );
    Assert.isFalse(columns.get('TODO').hasMore);
    Assert.isNull(columns.get('TODO').nextCursor);
    Assert.areEqual(2, columns.get('IN_PROGRESS').totalCount);
    Assert.areEqual(
      new List<String>{ 'BRD-8' },
      keys(columns.get('DONE').items),
      'DONE shows the last 14 days only'
    );
    Assert.areEqual(1, columns.get('DONE').totalCount);
  }

  @IsTest
  static void itemsCarryWhatACardShows() {
    Map<String, BoardColumnDto> columns = byKey(board('BrdOwner', null, null));
    WorkItemDto assigned;
    WorkItemDto subtask;
    for (WorkItemDto item : columns.get('IN_PROGRESS').items) {
      if (item.isSubtask) {
        subtask = item;
      } else {
        assigned = item;
      }
    }
    Assert.areEqual(user('BrdMember').Id, assigned.assigneeId);
    Assert.isNotNull(assigned.assigneeName);
    Assert.isNotNull(assigned.lastModifiedAt);
    Assert.areEqual('BRD-1', subtask.parentKey);
    Assert.areEqual('Item 1', subtask.parentTitle);
    Assert.areEqual('IN_PROGRESS', subtask.statusCategory);
    Assert.isNotNull(columns.get('DONE').items[0].completedAt);
  }

  @IsTest
  static void loadMorePagesThroughAColumn() {
    BoardColumnDto todo = byKey(board('BrdMember', null, 2)).get('TODO');
    Assert.areEqual(2, todo.items.size());
    Assert.isTrue(todo.hasMore);
    Assert.areEqual(5, todo.totalCount);

    List<String> seen = keys(todo.items);
    BoardPageRequest request = new BoardPageRequest();
    request.projectId = projectId();
    request.statusKey = 'TODO';
    request.pageSize = 2;
    request.cursor = todo.nextCursor;
    System.runAs(user('BrdMember')) {
      Integer pages = 0;
      while (request.cursor != null && pages++ < 5) {
        BoardPageDto page = BoardController.loadMore(request);
        seen.addAll(keys(page.items));
        request.cursor = page.nextCursor;
        Assert.areEqual(page.hasMore, page.nextCursor != null);
      }
    }
    Assert.areEqual(
      new List<String>{ 'BRD-1', 'BRD-2', 'BRD-3', 'BRD-4', 'BRD-5' },
      seen,
      'every item once, in order'
    );
  }

  @IsTest
  static void filtersNarrowEveryColumn() {
    BoardFilters byAssignee = new BoardFilters();
    byAssignee.assigneeId = user('BrdMember').Id;
    Map<String, BoardColumnDto> columns = byKey(
      board('BrdOwner', byAssignee, null)
    );
    Assert.areEqual(0, columns.get('TODO').totalCount);
    Assert.areEqual(1, columns.get('IN_PROGRESS').totalCount);
    Assert.areEqual(
      new List<String>{ 'BRD-7' },
      keys(columns.get('IN_PROGRESS').items)
    );

    BoardFilters mine = new BoardFilters();
    mine.mineOnly = true;
    Assert.areEqual(
      1,
      byKey(board('BrdMember', mine, null)).get('IN_PROGRESS').totalCount
    );
    Assert.areEqual(
      0,
      byKey(board('BrdOwner', mine, null)).get('IN_PROGRESS').totalCount,
      'the owner has no items assigned'
    );
  }

  @IsTest
  static void anArchivedProjectGivesAReadOnlyBoard() {
    Database.update(
      new Project__c(Id = projectId(), Is_Archived__c = true),
      System.AccessLevel.SYSTEM_MODE
    );
    Assert.isTrue(board('BrdOwner', null, null).readOnly);
  }

  @IsTest
  static void outsidersGetNotFound() {
    try {
      board('BrdOutsider', null, null);
      Assert.fail('outsiders must not see the board');
    } catch (AuraHandledException e) {
      Assert.areEqual(ErrorCodes.NOT_FOUND, codeOf(e));
    }
  }

  @IsTest
  static void badLoadMoreRequestsAreValidationErrors() {
    BoardPageRequest request = new BoardPageRequest();
    request.projectId = projectId();
    request.statusKey = 'TODO';
    request.cursor = 'not-a-cursor';
    for (
      BoardPageRequest bad : new List<BoardPageRequest>{
        request,
        new BoardPageRequest(),
        null
      }
    ) {
      try {
        BoardController.loadMore(bad);
        Assert.fail('expected a validation error');
      } catch (AuraHandledException e) {
        Assert.areEqual(ErrorCodes.VALIDATION, codeOf(e));
      }
    }
  }

  @IsTest
  static void pageSizeIsClamped() {
    BoardColumnDto todo = byKey(board('BrdOwner', null, 0)).get('TODO');
    Assert.areEqual(5, todo.items.size(), 'default 50');
    todo = byKey(board('BrdOwner', null, 5000)).get('TODO');
    Assert.areEqual(5, todo.items.size(), 'at most 200');
  }

  @IsTest
  static void theBoardStaysWithinAFewQueries() {
    Id projectId = projectId();
    Integer used;
    System.runAs(user('BrdMember')) {
      Integer before = Limits.getQueries();
      BoardService.instance.getBoard(projectId, null, null);
      used = Limits.getQueries() - before;
    }
    // workflow + project + count + one per status (3)
    Assert.areEqual(6, used);
  }
}
