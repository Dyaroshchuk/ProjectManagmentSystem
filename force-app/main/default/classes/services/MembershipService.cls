/**
 * @description Workspace membership use cases: add (or reactivate), change role, remove
 * (soft) and transfer ownership. Only the workspace Owner and Admins may call them
 * ({@link PermissionService}). DML runs in USER_MODE.
 *
 * Invariants are enforced by the triggers, not here (rule 1): one active Owner per
 * workspace ({@code LAST_OWNER}, single owner), required fields, unique membership, the
 * new owner being an active member. Their {@code [CODE]} errors are rethrown as
 * {@link PmimpException}. Group membership follows asynchronously.
 */
public with sharing class MembershipService {
  /**
   * @description Service instance; tests may replace it with a stub.
   */
  @TestVisible
  public static MembershipService instance {
    get {
      if (instance == null) {
        instance = new MembershipService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Adds users to workspaces. A user whose membership was removed gets the
   * same record back (reactivated with the new role), so there is always one record per
   * user and workspace.
   * @param requests workspace, user and role per new member
   * @return the inserted or reactivated members, in request order
   * @throws ForbiddenException if the caller doesn't manage every workspace
   * @throws ValidationException for an inactive user or an already active member (details: rowIndex)
   */
  public List<Workspace_Member__c> addMembers(List<NewMember> requests) {
    List<Workspace_Member__c> result = new List<Workspace_Member__c>();
    if (requests == null || requests.isEmpty()) {
      return result;
    }
    Set<Id> workspaceIds = new Set<Id>();
    Set<Id> userIds = new Set<Id>();
    for (NewMember request : requests) {
      workspaceIds.add(request.workspaceId);
      userIds.add(request.userId);
    }
    PermissionService.instance.requireRole(
      workspaceIds,
      PermissionService.MANAGER_ROLES
    );

    Set<Id> activeUserIds = activeUsers(userIds);
    Map<String, Workspace_Member__c> existingByKey = existingMemberships(
      workspaceIds,
      userIds
    );
    List<Workspace_Member__c> toInsert = new List<Workspace_Member__c>();
    List<Workspace_Member__c> toReactivate = new List<Workspace_Member__c>();
    Set<String> seen = new Set<String>();
    for (Integer i = 0; i < requests.size(); i++) {
      NewMember request = requests[i];
      String key = request.workspaceId + ':' + request.userId;
      Workspace_Member__c existing = existingByKey.get(key);
      Boolean alreadyMember =
        !seen.add(key) ||
        (existing != null &&
        existing.Status__c == WorkspaceMemberTriggerHandler.STATUS_ACTIVE);
      validateRow(i, activeUserIds.contains(request.userId), alreadyMember);
      Workspace_Member__c member = toRecord(request, existing);
      if (existing == null) {
        toInsert.add(member);
      } else {
        toReactivate.add(member);
      }
      result.add(member);
    }
    try {
      Database.insert(toInsert, System.AccessLevel.USER_MODE);
      Database.update(toReactivate, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    }
    return result;
  }

  /**
   * @description Changes member roles (Admin, Member, Viewer). The Owner can't be demoted
   * and nobody can be made Owner here: use {@link #transferOwnership(Id, Id)}.
   * @param roleByMemberId new role per member ID
   * @throws NotFoundException if a member isn't visible
   * @throws ForbiddenException if the caller doesn't manage the workspace
   * @throws PmimpException LAST_OWNER or VALIDATION from the member trigger
   */
  public void changeRoles(Map<Id, String> roleByMemberId) {
    if (roleByMemberId == null || roleByMemberId.isEmpty()) {
      return;
    }
    requireManagedMembers(roleByMemberId.keySet());
    List<Workspace_Member__c> updates = new List<Workspace_Member__c>();
    for (Id memberId : roleByMemberId.keySet()) {
      updates.add(
        new Workspace_Member__c(
          Id = memberId,
          Role__c = roleByMemberId.get(memberId)
        )
      );
    }
    updateMembers(updates);
  }

  /**
   * @description Removes members (soft: Status = Removed). The record stays, so a later
   * add reactivates it.
   * @param memberIds members to remove
   * @throws NotFoundException if a member isn't visible
   * @throws ForbiddenException if the caller doesn't manage the workspace
   * @throws PmimpException LAST_OWNER when removing the Owner
   */
  public void removeMembers(Set<Id> memberIds) {
    if (memberIds == null || memberIds.isEmpty()) {
      return;
    }
    requireManagedMembers(memberIds);
    List<Workspace_Member__c> updates = new List<Workspace_Member__c>();
    for (Id memberId : memberIds) {
      updates.add(
        new Workspace_Member__c(
          Id = memberId,
          Status__c = WorkspaceMemberTriggerHandler.STATUS_REMOVED
        )
      );
    }
    updateMembers(updates);
  }

  /**
   * @description Makes an active member the workspace owner. The Workspace trigger checks
   * the new owner and swaps the roles (new owner -> Owner, old owner -> Admin).
   * @param workspaceId workspace
   * @param newOwnerId user who becomes the owner
   * @throws ForbiddenException unless the caller is the Owner or an Admin
   * @throws PmimpException VALIDATION when the new owner isn't an active member
   */
  public void transferOwnership(Id workspaceId, Id newOwnerId) {
    PermissionService.instance.requireRole(
      new Set<Id>{ workspaceId },
      PermissionService.MANAGER_ROLES
    );
    try {
      SharingService.instance.transferWorkspaceOwnership(
        new Map<Id, Id>{ workspaceId => newOwnerId }
      );
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    }
  }

  private static Set<Id> activeUsers(Set<Id> userIds) {
    return new Map<Id, User>(
        [
          SELECT Id
          FROM User
          WHERE Id IN :userIds AND IsActive = TRUE
          WITH USER_MODE
        ]
      )
      .keySet();
  }

  // Memberships (any status) by WorkspaceId:UserId.
  private static Map<String, Workspace_Member__c> existingMemberships(
    Set<Id> workspaceIds,
    Set<Id> userIds
  ) {
    Map<String, Workspace_Member__c> existingByKey = new Map<String, Workspace_Member__c>();
    for (
      Workspace_Member__c member : WorkspaceMemberSelector.instance.selectByWorkspacesAndUsers(
        workspaceIds,
        userIds
      )
    ) {
      existingByKey.put(member.Unique_Key__c, member);
    }
    return existingByKey;
  }

  // Rejects inactive users and users who are (or are requested to become) active twice.
  private static void validateRow(
    Integer rowIndex,
    Boolean userActive,
    Boolean alreadyMember
  ) {
    if (!userActive) {
      throw rowError(
        System.Label.PMIMP_Error_User_Inactive,
        'userId',
        rowIndex
      );
    }
    if (alreadyMember) {
      throw rowError(
        System.Label.PMIMP_Error_Already_Member,
        'userId',
        rowIndex
      );
    }
  }

  // New membership, or the removed one reactivated with the new role.
  private static Workspace_Member__c toRecord(
    NewMember request,
    Workspace_Member__c existing
  ) {
    if (existing == null) {
      return new Workspace_Member__c(
        Workspace__c = request.workspaceId,
        User__c = request.userId,
        Role__c = request.role
      );
    }
    return new Workspace_Member__c(
      Id = existing.Id,
      Role__c = request.role,
      Status__c = WorkspaceMemberTriggerHandler.STATUS_ACTIVE
    );
  }

  private static void requireManagedMembers(Set<Id> memberIds) {
    Set<Id> workspaceIds = new Set<Id>();
    List<Workspace_Member__c> members = WorkspaceMemberSelector.instance.selectById(
      memberIds
    );
    if (members.size() != memberIds.size()) {
      throw new NotFoundException(System.Label.PMIMP_Error_Member_Not_Found);
    }
    for (Workspace_Member__c member : members) {
      workspaceIds.add(member.Workspace__c);
    }
    PermissionService.instance.requireRole(
      workspaceIds,
      PermissionService.MANAGER_ROLES
    );
  }

  private static void updateMembers(List<Workspace_Member__c> updates) {
    try {
      Database.update(updates, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    }
  }

  private static ValidationException rowError(
    String message,
    String field,
    Integer rowIndex
  ) {
    return (ValidationException) new ValidationException(message)
      .withField(field)
      .withDetails(new Map<String, Object>{ 'rowIndex' => rowIndex });
  }

  /**
   * @description Input for a new member.
   */
  public class NewMember {
    /** @description Workspace to join. */
    public Id workspaceId;
    /** @description User to add. */
    public Id userId;
    /** @description Admin, Member or Viewer. */
    public String role;

    /**
     * @description Creates a request.
     * @param workspaceId workspace
     * @param userId user
     * @param role Admin, Member or Viewer
     */
    public NewMember(Id workspaceId, Id userId, String role) {
      this.workspaceId = workspaceId;
      this.userId = userId;
      this.role = role;
    }
  }
}
