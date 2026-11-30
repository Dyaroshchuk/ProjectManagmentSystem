/**
 * @description LWC entry point of the activity timeline. Thin (rule 4): delegates to
 * {@link ActivityService} and turns errors into the {@link ErrorDto} payload.
 */
public with sharing class ActivityController {
  /**
   * @description One page of a work item's history, newest first.
   * @param workItemId work item (the record page's recordId)
   * @param pageSize entries per page, may be null (50)
   * @param offset entries to skip, may be null (0)
   * @return the page
   */
  @AuraEnabled
  public static ActivityPageDto getItemActivity(
    Id workItemId,
    Integer pageSize,
    Integer offset
  ) {
    try {
      return ActivityService.instance.getItemActivity(
        workItemId,
        pageSize,
        offset
      );
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }
}
