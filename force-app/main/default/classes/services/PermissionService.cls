/**
 * @description In-app rights of the running user, from their active workspace
 * memberships (HLD/LLD section 6: Owner and Admin manage the workspace, Members edit
 * items, Viewers read).
 */
public with sharing class PermissionService {
  /** @description Roles that manage members, projects and workflows. */
  public static final Set<String> MANAGER_ROLES = new Set<String>{
    'Owner',
    'Admin'
  };

  /** @description Roles that create, edit and move work items (everyone but Viewers). */
  public static final Set<String> EDITOR_ROLES = new Set<String>{
    'Owner',
    'Admin',
    'Member'
  };

  /**
   * @description Service instance; tests may replace it with a stub.
   */
  @TestVisible
  public static PermissionService instance {
    get {
      if (instance == null) {
        instance = new PermissionService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Active role of the running user per workspace (workspaces where the user
   * is not an active member are absent).
   * @param workspaceIds workspaces
   * @return role by workspace ID
   */
  public Map<Id, String> getRoles(Set<Id> workspaceIds) {
    Map<Id, String> roleByWorkspace = new Map<Id, String>();
    if (workspaceIds == null || workspaceIds.isEmpty()) {
      return roleByWorkspace;
    }
    for (
      Workspace_Member__c member : WorkspaceMemberSelector.instance.selectByWorkspacesAndUsers(
        workspaceIds,
        new Set<Id>{ UserInfo.getUserId() }
      )
    ) {
      if (member.Status__c == WorkspaceMemberTriggerHandler.STATUS_ACTIVE) {
        roleByWorkspace.put(member.Workspace__c, member.Role__c);
      }
    }
    return roleByWorkspace;
  }

  /**
   * @description Throws unless the running user has one of the roles in every workspace.
   * @param workspaceIds workspaces
   * @param allowedRoles accepted roles
   * @throws ForbiddenException otherwise
   */
  public void requireRole(Set<Id> workspaceIds, Set<String> allowedRoles) {
    Map<Id, String> roles = getRoles(workspaceIds);
    for (Id workspaceId : workspaceIds) {
      if (!allowedRoles.contains(roles.get(workspaceId))) {
        throw new ForbiddenException(
            System.Label.PMIMP_Error_Not_Workspace_Admin
          )
          .withDetails(new Map<String, Object>{ 'workspaceId' => workspaceId });
      }
    }
  }
}
