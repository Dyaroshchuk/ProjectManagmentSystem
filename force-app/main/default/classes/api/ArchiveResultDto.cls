/**
 * @description Result of POST /v1/work-items/{id}/archive: with ?preview=true nothing is
 * archived and subtaskCount says how many active subtasks would go with the item.
 */
public with sharing class ArchiveResultDto {
  /** @description True when the item was archived. */
  public Boolean archived;
  /** @description Active subtasks archived (or that would be) with the item. */
  public Integer subtaskCount;

  /**
   * @description A preview: nothing archived.
   * @param subtaskCount active subtasks that would go with the item
   * @return the result
   */
  public static ArchiveResultDto preview(Integer subtaskCount) {
    ArchiveResultDto dto = new ArchiveResultDto();
    dto.archived = false;
    dto.subtaskCount = subtaskCount;
    return dto;
  }

  /**
   * @description The item was archived.
   * @param subtaskCount active subtasks archived with it
   * @return the result
   */
  public static ArchiveResultDto archived(Integer subtaskCount) {
    ArchiveResultDto dto = preview(subtaskCount);
    dto.archived = true;
    return dto;
  }
}
