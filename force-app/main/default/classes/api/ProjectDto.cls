/**
 * @description A project (GET /v1/workspaces/{id}/projects, POST /v1/projects).
 */
public with sharing class ProjectDto {
  /** @description Project ID. */
  public Id id;
  /** @description Workspace ID. */
  public Id workspaceId;
  /** @description Name. */
  public String name;
  /** @description Work item key prefix, e.g. PRJ. */
  public String keyPrefix;
  /** @description Description. */
  public String description;
  /** @description True when archived (read-only). */
  public Boolean isArchived;

  /**
   * @description DTO of a project.
   * @param project project with Name, Workspace__c, Key_Prefix__c, Description__c,
   * Is_Archived__c
   * @return the DTO
   */
  public static ProjectDto fromRecord(Project__c project) {
    ProjectDto dto = new ProjectDto();
    dto.id = project.Id;
    dto.workspaceId = project.Workspace__c;
    dto.name = project.Name;
    dto.keyPrefix = project.Key_Prefix__c;
    dto.description = project.Description__c;
    dto.isArchived = project.Is_Archived__c == true;
    return dto;
  }
}
