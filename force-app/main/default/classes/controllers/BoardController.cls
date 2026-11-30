/**
 * @description LWC entry points of the Kanban board. Thin (rule 4): delegates to
 * {@link BoardService} and turns errors into the {@link ErrorDto} payload of an
 * AuraHandledException. Both methods are cacheable (read-only).
 */
public with sharing class BoardController {
  /**
   * @description The board of a project.
   * @param projectId project (the record page's recordId)
   * @param filters assignee / my items, may be null
   * @param pageSize items per column, may be null (50)
   * @return the board
   */
  @AuraEnabled(cacheable=true)
  public static BoardDto getBoard(
    Id projectId,
    BoardFilters filters,
    Integer pageSize
  ) {
    try {
      return BoardService.instance.getBoard(projectId, filters, pageSize);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description The next items of one column.
   * @param request project, status, filters, cursor, page size
   * @return the page
   */
  @AuraEnabled(cacheable=true)
  public static BoardPageDto loadMore(BoardPageRequest request) {
    try {
      return BoardService.instance.loadMore(request);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }
}
