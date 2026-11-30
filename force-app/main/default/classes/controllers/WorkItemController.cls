/**
 * @description LWC entry points for work items. Thin (rule 4): delegates to
 * {@link WorkItemService} (moves) and {@link WorkItemEditService} (read, create, edit,
 * archive) and turns errors into the {@link ErrorDto} payload.
 */
public with sharing class WorkItemController {
  /**
   * @description Moves a card (drag and drop, "Move to...").
   * @param request item, target status, neighbours, last seen change, reopen confirmation
   * @return the moved item
   */
  @AuraEnabled
  public static WorkItemDto moveItem(MoveRequest request) {
    try {
      return WorkItemService.instance.move(request);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description One item with its description and subtasks (item modal).
   * @param itemId item
   * @return the detail
   */
  @AuraEnabled
  public static WorkItemDetailDto getItem(Id itemId) {
    try {
      return WorkItemEditService.instance.getDetail(itemId);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Creates an item or a subtask.
   * @param input title, project or parent, fields, reopen confirmation
   * @return the new item
   */
  @AuraEnabled
  public static WorkItemDto createItem(ItemInput input) {
    try {
      return WorkItemEditService.instance.create(input);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Edits an item.
   * @param input id, lastModifiedAt, fields, reopen confirmation
   * @return the saved item
   */
  @AuraEnabled
  public static WorkItemDto updateItem(ItemInput input) {
    try {
      return WorkItemEditService.instance.updateItem(input);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description How many subtasks archiving the item would archive too (for the warning).
   * @param itemId item
   * @return number of active subtasks
   */
  @AuraEnabled
  public static Integer previewArchive(Id itemId) {
    try {
      return WorkItemEditService.instance.previewArchive(itemId);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Archives an item and its active subtasks.
   * @param itemId item
   * @return number of subtasks archived with it
   */
  @AuraEnabled
  public static Integer archiveItem(Id itemId) {
    try {
      return WorkItemEditService.instance.archive(itemId);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }

  /**
   * @description Who may be assigned items of a project.
   * @param projectId project
   * @return active members by name
   */
  @AuraEnabled(cacheable=true)
  public static List<MemberDto> getAssignees(Id projectId) {
    try {
      return WorkItemEditService.instance.getAssignees(projectId);
    } catch (Exception e) {
      throw ErrorDto.fromException(e).toAuraHandledException();
    }
  }
}
