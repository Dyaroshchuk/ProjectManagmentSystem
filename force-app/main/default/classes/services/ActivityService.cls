/**
 * @description A work item's history for the timeline and the REST API. Rows are read in
 * USER_MODE (who may see the item may see its history) and their raw values made readable:
 * status keys become the workflow's labels, user IDs names, item IDs keys, field API names
 * labels, and date-time values are marked so clients format them.
 */
public with sharing class ActivityService {
  /** @description Entries per page when the caller doesn't say. */
  public static final Integer DEFAULT_PAGE_SIZE = 50;
  /** @description Upper bound on entries per page. */
  public static final Integer MAX_PAGE_SIZE = 200;
  /** @description Upper bound on the offset (SOQL OFFSET). */
  public static final Integer MAX_OFFSET = 2000;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static ActivityService instance {
    get {
      if (instance == null) {
        instance = new ActivityService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description One page of a work item's history, newest first.
   * @param workItemId work item
   * @param pageSize entries per page (default 50, at most 200)
   * @param offset entries to skip (from ActivityPageDto.nextOffset)
   * @return the page
   * @throws NotFoundException if the caller can't see the item
   */
  public ActivityPageDto getItemActivity(
    Id workItemId,
    Integer pageSize,
    Integer offset
  ) {
    List<Work_Item__c> items = workItemId == null
      ? new List<Work_Item__c>()
      : WorkItemSelector.instance.selectById(new Set<Id>{ workItemId });
    if (items.isEmpty()) {
      throw (NotFoundException) new NotFoundException(
          Label.PMIMP_Error_Item_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'itemId' => workItemId });
    }
    Integer size = pageSize == null ||
      pageSize < 1
      ? DEFAULT_PAGE_SIZE
      : Math.min(pageSize, MAX_PAGE_SIZE);
    Integer skip = offset == null ||
      offset < 0
      ? 0
      : Math.min(offset, MAX_OFFSET);
    List<Activity_Log__c> rows = ActivityLogSelector.instance.selectByWorkItem(
      workItemId,
      size + 1,
      skip
    );
    ActivityPageDto page = new ActivityPageDto();
    page.hasMore = rows.size() > size;
    if (page.hasMore) {
      rows.remove(size);
      page.nextOffset = skip + size;
    }
    page.entries = ActivityValues.readable(rows, items[0].Project__c);
    return page;
  }
}
