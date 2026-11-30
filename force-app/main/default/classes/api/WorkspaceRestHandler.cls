/**
 * @description /v1/workspaces: the caller's workspaces, create, transfer ownership,
 * members (list, add, change role, remove) and the projects of a workspace.
 */
public with sharing class WorkspaceRestHandler implements PmimpRestHandler {
  private static final String MEMBER_PATH = '/workspaces/{id}/members/{memberId}';

  /** @description Body of POST /v1/workspaces. */
  public class NewWorkspaceBody {
    /** @description Name (required). */
    public String name;
    /** @description Description. */
    public String description;
  }

  /** @description Body of the member endpoints and transfer-ownership. */
  public class MemberBody {
    /** @description User to add, or the new owner. */
    public Id userId;
    /** @description Role: Owner, Admin, Member or Viewer. */
    public String role;
  }

  /**
   * @description Routes of this resource.
   * @return routes
   */
  public List<RestRoute> routes() {
    return new List<RestRoute>{
      new RestRoute('GET', '/workspaces', 'list'),
      new RestRoute('POST', '/workspaces', 'create'),
      new RestRoute('POST', '/workspaces/{id}/transfer-ownership', 'transfer'),
      new RestRoute('GET', '/workspaces/{id}/members', 'members'),
      new RestRoute('POST', '/workspaces/{id}/members', 'addMember'),
      new RestRoute('PATCH', MEMBER_PATH, 'changeRole'),
      new RestRoute('DELETE', MEMBER_PATH, 'removeMember'),
      new RestRoute('GET', '/workspaces/{id}/projects', 'projects')
    };
  }

  /**
   * @description Runs one action.
   * @param action action of the matched route
   * @param call the request
   * @return response DTO
   */
  public Object handle(String action, RestCall call) {
    switch on action {
      when 'list' {
        return WorkspaceReadService.instance.getMyWorkspaces();
      }
      when 'create' {
        return create(call);
      }
      when 'transfer' {
        MemberBody body = (MemberBody) call.bodyAs(MemberBody.class);
        MembershipService.instance.transferOwnership(
          call.pathId('id'),
          body.userId
        );
        return null;
      }
      when 'members' {
        return WorkspaceReadService.instance.getMembers(call.pathId('id'));
      }
      when 'projects' {
        Id workspaceId = call.pathId('id');
        return call.queryBoolean('includeArchived') == true
          ? WorkspaceReadService.instance.getAllProjects(workspaceId)
          : WorkspaceReadService.instance.getProjects(workspaceId);
      }
      when else {
        return memberAction(action, call);
      }
    }
  }

  private static WorkspaceDto create(RestCall call) {
    NewWorkspaceBody body = (NewWorkspaceBody) call.bodyAs(
      NewWorkspaceBody.class
    );
    Workspace__c workspace = WorkspaceService.instance.createWorkspaces(
      new List<WorkspaceService.NewWorkspace>{
        new WorkspaceService.NewWorkspace(body.name, body.description)
      }
    )[0];
    call.status = 201;
    return WorkspaceDto.fromRecord(workspace, 'Owner');
  }

  private static MemberDto memberAction(String action, RestCall call) {
    Id workspaceId = call.pathId('id');
    if (action == 'addMember') {
      MemberBody body = (MemberBody) call.bodyAs(MemberBody.class);
      Workspace_Member__c member = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(workspaceId, body.userId, body.role)
        }
      )[0];
      call.status = 201;
      return WorkspaceReadService.instance.getMember(workspaceId, member.Id);
    }
    Id memberId = call.pathId('memberId');
    WorkspaceReadService.instance.getMember(workspaceId, memberId); // 404 if not there
    if (action == 'changeRole') {
      MemberBody body = (MemberBody) call.bodyAs(MemberBody.class);
      MembershipService.instance.changeRoles(
        new Map<Id, String>{ memberId => body.role }
      );
      return WorkspaceReadService.instance.getMember(workspaceId, memberId);
    }
    MembershipService.instance.removeMembers(new Set<Id>{ memberId });
    return null;
  }
}
