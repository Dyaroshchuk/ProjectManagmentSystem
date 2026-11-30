/**
 * @description Flow action: add users to workspaces (a removed member is reactivated). Used
 * by the PMIMP_Add_Workspace_Member screen flow. All requests go to MembershipService in
 * one call. Any error fails the whole call with "[CODE] message (request n)".
 */
public with sharing class AddWorkspaceMemberAction {
  /** @description One member to add. */
  public class Request {
    /** @description Workspace. */
    @InvocableVariable(label='Workspace ID' required=true)
    public Id workspaceId;
    /** @description User to add. */
    @InvocableVariable(label='User ID' required=true)
    public Id userId;
    /** @description Admin, Member or Viewer; blank = Member. */
    @InvocableVariable(
      label='Role'
      description='Admin, Member or Viewer; blank for Member'
    )
    public String role;
  }

  /** @description The membership. */
  public class Result {
    /** @description Membership record ID. */
    @InvocableVariable(label='Member ID')
    public Id memberId;
  }

  /**
   * @description Adds the members.
   * @param requests members to add
   * @return one result per request, in order
   */
  @InvocableMethod(
    label='PMIMP: Add Workspace Member'
    description='Adds users to PMIMP workspaces with a role.'
    category='PMIMP'
  )
  public static List<Result> addMembers(List<Request> requests) {
    try {
      List<MembershipService.NewMember> members = new List<MembershipService.NewMember>();
      for (Request request : requests) {
        members.add(
          new MembershipService.NewMember(
            request.workspaceId,
            request.userId,
            String.isBlank(request.role) ? 'Member' : request.role
          )
        );
      }
      List<Result> results = new List<Result>();
      for (
        Workspace_Member__c member : MembershipService.instance.addMembers(
          members
        )
      ) {
        Result result = new Result();
        result.memberId = member.Id;
        results.add(result);
      }
      return results;
    } catch (Exception e) {
      throw InvocableErrors.toActionException('AddWorkspaceMemberAction', e);
    }
  }
}
