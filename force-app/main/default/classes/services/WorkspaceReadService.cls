/**
 * @description Read use cases of workspaces for the REST API: the caller's workspaces, a
 * workspace's members and projects. Queries run in USER_MODE, so a workspace the caller
 * can't see is NOT_FOUND.
 */
public with sharing class WorkspaceReadService {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkspaceReadService instance {
    get {
      if (instance == null) {
        instance = new WorkspaceReadService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Workspaces where the caller is an active member, by name.
   * @return workspaces with the caller's role
   */
  public List<WorkspaceDto> getMyWorkspaces() {
    List<WorkspaceDto> workspaces = new List<WorkspaceDto>();
    for (Workspace_Member__c member : [
      SELECT
        Role__c,
        Workspace__c,
        Workspace__r.Name,
        Workspace__r.Description__c,
        Workspace__r.Is_Archived__c
      FROM Workspace_Member__c
      WHERE
        User__c = :UserInfo.getUserId()
        AND Status__c = :WorkspaceMemberTriggerHandler.STATUS_ACTIVE
      WITH USER_MODE
      ORDER BY Workspace__r.Name
      LIMIT 2000
    ]) {
      Workspace__c workspace = member.Workspace__r;
      workspace.Id = member.Workspace__c;
      workspaces.add(WorkspaceDto.fromRecord(workspace, member.Role__c));
    }
    return workspaces;
  }

  /**
   * @description Active members of a workspace, by name.
   * @param workspaceId workspace
   * @return members
   * @throws NotFoundException if the caller can't see the workspace
   */
  public List<MemberDto> getMembers(Id workspaceId) {
    requireVisible(workspaceId);
    List<MemberDto> members = new List<MemberDto>();
    for (
      Workspace_Member__c member : WorkspaceMemberSelector.instance.selectActiveByWorkspace(
        workspaceId
      )
    ) {
      members.add(MemberDto.fromRecord(member));
    }
    return members;
  }

  /**
   * @description One membership of a workspace.
   * @param workspaceId workspace
   * @param memberId membership record
   * @return the member
   * @throws NotFoundException unless the caller can see it in that workspace
   */
  public MemberDto getMember(Id workspaceId, Id memberId) {
    List<Workspace_Member__c> members = WorkspaceMemberSelector.instance.selectById(
      new Set<Id>{ memberId }
    );
    if (members.isEmpty() || members[0].Workspace__c != workspaceId) {
      throw (NotFoundException) new NotFoundException(
          System.Label.PMIMP_Error_Member_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'memberId' => memberId });
    }
    return MemberDto.fromRecord(members[0]);
  }

  /**
   * @description Active projects of a workspace, by name.
   * @param workspaceId workspace
   * @return projects
   * @throws NotFoundException if the caller can't see the workspace
   */
  public List<ProjectDto> getProjects(Id workspaceId) {
    return projectsOf(workspaceId, new Set<Boolean>{ false });
  }

  /**
   * @description All projects of a workspace, archived ones included, by name.
   * @param workspaceId workspace
   * @return projects
   * @throws NotFoundException if the caller can't see the workspace
   */
  public List<ProjectDto> getAllProjects(Id workspaceId) {
    return projectsOf(workspaceId, new Set<Boolean>{ false, true });
  }

  /**
   * @description Projects by ID, as DTOs.
   * @param projectIds projects
   * @return visible projects
   */
  public List<ProjectDto> getProjectsById(Set<Id> projectIds) {
    List<ProjectDto> projects = new List<ProjectDto>();
    for (Project__c project : [
      SELECT
        Id,
        Name,
        Workspace__c,
        Key_Prefix__c,
        Description__c,
        Is_Archived__c
      FROM Project__c
      WHERE Id IN :projectIds
      WITH USER_MODE
      ORDER BY Name
    ]) {
      projects.add(ProjectDto.fromRecord(project));
    }
    return projects;
  }

  private static List<ProjectDto> projectsOf(
    Id workspaceId,
    Set<Boolean> archivedStates
  ) {
    requireVisible(workspaceId);
    List<ProjectDto> projects = new List<ProjectDto>();
    for (Project__c project : [
      SELECT
        Id,
        Name,
        Workspace__c,
        Key_Prefix__c,
        Description__c,
        Is_Archived__c
      FROM Project__c
      WHERE Workspace__c = :workspaceId AND Is_Archived__c IN :archivedStates
      WITH USER_MODE
      ORDER BY Name
      LIMIT 2000
    ]) {
      projects.add(ProjectDto.fromRecord(project));
    }
    return projects;
  }

  private static void requireVisible(Id workspaceId) {
    if (
      [
        SELECT COUNT()
        FROM Workspace__c
        WHERE Id = :workspaceId
        WITH USER_MODE
      ] == 0
    ) {
      throw (NotFoundException) new NotFoundException(
          System.Label.PMIMP_Error_Workspace_Not_Found
        )
        .withDetails(new Map<String, Object>{ 'workspaceId' => workspaceId });
    }
  }
}
