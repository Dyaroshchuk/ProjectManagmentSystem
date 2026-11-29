/**
 * @description Queries Workspace_Member__c in USER_MODE (the running user only sees
 * members of workspaces they can see).
 */
public with sharing class WorkspaceMemberSelector extends SelectorBase {
  /**
   * @description Selector instance; tests may replace it with a stub.
   */
  @TestVisible
  public static WorkspaceMemberSelector instance {
    get {
      if (instance == null) {
        instance = new WorkspaceMemberSelector();
      }
      return instance;
    }
    private set;
  }

  protected override Schema.SObjectType getSObjectType() {
    return Workspace_Member__c.SObjectType;
  }

  protected override List<Schema.SObjectField> getFields() {
    return new List<Schema.SObjectField>{
      Workspace_Member__c.Workspace__c,
      Workspace_Member__c.User__c,
      Workspace_Member__c.Role__c,
      Workspace_Member__c.Status__c,
      Workspace_Member__c.Unique_Key__c
    };
  }

  /**
   * @description Members by ID.
   * @param memberIds member IDs
   * @return visible members
   */
  public List<Workspace_Member__c> selectById(Set<Id> memberIds) {
    return (List<Workspace_Member__c>) selectSObjectsById(memberIds);
  }

  /**
   * @description Memberships (any status) of these users in these workspaces.
   * @param workspaceIds workspaces
   * @param userIds users
   * @return members
   */
  public List<Workspace_Member__c> selectByWorkspacesAndUsers(
    Set<Id> workspaceIds,
    Set<Id> userIds
  ) {
    return (List<Workspace_Member__c>) query(
      'Workspace__c IN :workspaceIds AND User__c IN :userIds',
      new Map<String, Object>{
        'workspaceIds' => workspaceIds,
        'userIds' => userIds
      }
    );
  }
}
