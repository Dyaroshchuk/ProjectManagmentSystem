/**
 * @description A workspace as the caller sees it (GET /v1/workspaces).
 */
public with sharing class WorkspaceDto {
  /** @description Workspace ID. */
  public Id id;
  /** @description Name. */
  public String name;
  /** @description Description. */
  public String description;
  /** @description The caller's role: Owner, Admin, Member or Viewer. */
  public String role;
  /** @description True when archived (read-only). */
  public Boolean isArchived;

  /**
   * @description DTO of a workspace.
   * @param workspace workspace with Name, Description__c, Is_Archived__c
   * @param role the caller's role
   * @return the DTO
   */
  public static WorkspaceDto fromRecord(Workspace__c workspace, String role) {
    WorkspaceDto dto = new WorkspaceDto();
    dto.id = workspace.Id;
    dto.name = workspace.Name;
    dto.description = workspace.Description__c;
    dto.role = role;
    dto.isArchived = workspace.Is_Archived__c == true;
    return dto;
  }
}
