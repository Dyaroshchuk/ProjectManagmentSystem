/**
 * @description An active workspace member (assignee pickers, GET /v1/workspaces/{id}/members).
 */
public with sharing class MemberDto {
  /** @description Membership record (for PATCH/DELETE /v1/workspaces/{id}/members/{memberId}). */
  @AuraEnabled
  public Id memberId;
  /** @description User. */
  @AuraEnabled
  public Id userId;
  /** @description User's name. */
  @AuraEnabled
  public String name;
  /** @description Owner, Admin, Member or Viewer. */
  @AuraEnabled
  public String role;

  /**
   * @description DTO of a membership.
   * @param member membership with User__r.Name and Role__c
   * @return the DTO
   */
  public static MemberDto fromRecord(Workspace_Member__c member) {
    MemberDto dto = new MemberDto();
    dto.memberId = member.Id;
    dto.userId = member.User__c;
    dto.name = member.User__r?.Name;
    dto.role = member.Role__c;
    return dto;
  }
}
