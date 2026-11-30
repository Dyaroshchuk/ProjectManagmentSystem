/**
 * Test data helpers shared by PMIMP test classes.
 */
@IsTest
public class PmimpTestData {
  /** Permission sets of a regular user who may create workspaces. */
  public static final List<String> CREATOR = new List<String>{
    'PMIMP_User',
    'PMIMP_Workspace_Creator'
  };
  /** Permission sets of a regular user. */
  public static final List<String> USER = new List<String>{ 'PMIMP_User' };

  /**
   * @description Creates an active Standard User with the given permission sets. Runs as
   * the current user to keep setup DML apart from the test business data.
   * @param lastName last name, also used in the username
   * @param permissionSetNames permission sets to assign
   * @return the user
   */
  public static User createUser(
    String lastName,
    List<String> permissionSetNames
  ) {
    return createUsers(lastName, 1, permissionSetNames)[0];
  }

  /**
   * @description Creates several users with the same permission sets.
   * @param lastName last name prefix
   * @param count number of users
   * @param permissionSetNames permission sets to assign
   * @return the users
   */
  public static List<User> createUsers(
    String lastName,
    Integer count,
    List<String> permissionSetNames
  ) {
    List<User> users = new List<User>();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
      String unique = String.valueOf(Crypto.getRandomInteger()).remove('-');
      for (Integer i = 0; i < count; i++) {
        users.add(
          new User(
            Username = 'pmimp.' +
              lastName.toLowerCase().deleteWhitespace() +
              i +
              '.' +
              unique +
              '@test.pmimp.example.com',
            Email = 'test@test.pmimp.example.com',
            LastName = lastName + (count > 1 ? ' ' + i : ''),
            Alias = 'pm' + String.valueOf(i).leftPad(3, '0'),
            ProfileId = p.Id,
            TimeZoneSidKey = 'GMT',
            LocaleSidKey = 'en_US',
            LanguageLocaleKey = 'en_US',
            EmailEncodingKey = 'UTF-8'
          )
        );
      }
      insert users;
      if (permissionSetNames != null && !permissionSetNames.isEmpty()) {
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [
          SELECT Id
          FROM PermissionSet
          WHERE Name IN :permissionSetNames
        ]) {
          for (User u : users) {
            assignments.add(
              new PermissionSetAssignment(
                AssigneeId = u.Id,
                PermissionSetId = ps.Id
              )
            );
          }
        }
        insert assignments;
      }
    }
    return users;
  }

  /**
   * @description Runs the jobs that queueables chained during Test.stopTest (Apex tests
   * can't chain; AsyncJobs keeps them), e.g. the group-apply step.
   * @return the jobs that were run
   */
  public static List<Queueable> runChainedJobs() {
    List<Queueable> jobs = AsyncJobs.takeChained();
    Assert.isFalse(jobs.isEmpty(), 'a queueable should have chained a job');
    System.runAs(new User(Id = UserInfo.getUserId())) {
      for (Queueable job : jobs) {
        job.execute(null);
      }
    }
    return jobs;
  }

  /**
   * @description Runs the group-apply step that GroupSyncQueueable chained.
   */
  public static void runChainedGroupSync() {
    runChainedJobs();
  }

  /**
   * @description Workspace owned by {@code owner} with its groups and shares already set
   * up (what the queueables do in production), so tests see real group-based access.
   * @param owner owner, needs PMIMP_User and PMIMP_Workspace_Creator
   * @param name workspace name
   * @return the workspace
   */
  public static Workspace__c createWorkspace(User owner, String name) {
    Workspace__c ws = new Workspace__c(Name = name);
    System.runAs(owner) {
      insert ws;
    }
    Map<Id, WorkspaceGroups> groups;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      groups = SharingService.instance.createWorkspaceGroups(
        new Set<Id>{ ws.Id }
      );
    }
    System.runAs(new User(Id = UserInfo.getUserId())) {
      SharingService.instance.applyWorkspaceGroups(groups);
    }
    return ws;
  }

  /**
   * @description Runs the member group sync synchronously (what SYNC_MEMBERS does async).
   * @param memberIds members to sync
   */
  public static void syncMemberGroups(Set<Id> memberIds) {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      SharingService.instance.syncMemberGroups(memberIds);
    }
  }

  /**
   * @description Suffixes (Admins, Editors, Viewers) of the workspace groups the user is a
   * direct member of.
   * @param workspaceId workspace
   * @param userId user
   * @return group suffixes
   */
  public static Set<String> groupsOf(Id workspaceId, Id userId) {
    Map<String, String> suffixByName = new Map<String, String>();
    for (String suffix : WorkspaceGroups.SUFFIXES) {
      suffixByName.put(
        WorkspaceGroups.developerName(workspaceId, suffix),
        suffix
      );
    }
    Set<String> names = suffixByName.keySet();
    Set<String> result = new Set<String>();
    for (GroupMember gm : [
      SELECT Group.DeveloperName
      FROM GroupMember
      WHERE Group.DeveloperName IN :names AND UserOrGroupId = :userId
      WITH SYSTEM_MODE
    ]) {
      result.add(suffixByName.get(gm.Group.DeveloperName));
    }
    return result;
  }

  /**
   * @description Project in a workspace; the Project trigger gives it the default
   * (Simple) workflow.
   * @param owner user who creates it (Owner or Admin of the workspace)
   * @param workspaceId workspace
   * @param prefix key prefix, also used in the name
   * @return the project, with the default (Simple) workflow
   */
  public static Project__c createProject(
    User owner,
    Id workspaceId,
    String prefix
  ) {
    Project__c project = new Project__c(
      Name = 'Project ' + prefix,
      Workspace__c = workspaceId,
      Key_Prefix__c = prefix
    );
    System.runAs(owner) {
      insert project;
    }
    return project;
  }

  /**
   * @description Items of a project, one per status key given, inserted as {@code user}.
   * @param user creator (needs edit access to the project's items)
   * @param project project
   * @param statusKeys status of each item
   * @return the items
   */
  public static List<Work_Item__c> createItems(
    User user,
    Project__c project,
    List<String> statusKeys
  ) {
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < statusKeys.size(); i++) {
      items.add(
        new Work_Item__c(
          Name = project.Key_Prefix__c + '-' + (i + 1),
          Title__c = 'Item ' + (i + 1),
          Project__c = project.Id,
          Status_Key__c = statusKeys[i]
        )
      );
    }
    System.runAs(user) {
      insert items;
    }
    return items;
  }

  /**
   * @description A workspace team with one project: users <prefix>Owner (creator),
   * <prefix>Member, <prefix>Viewer and <prefix>Outsider (not a member), every membership
   * synced to the groups, and a project with the default workflow.
   * @param userPrefix last-name prefix of the users, e.g. 'Mov'
   * @param keyPrefix project key prefix, e.g. 'MOV' (also the workspace name)
   * @return the project
   */
  public static Project__c createTeamProject(
    String userPrefix,
    String keyPrefix
  ) {
    User owner = createUser(userPrefix + 'Owner', CREATOR);
    User member = createUser(userPrefix + 'Member', USER);
    User viewer = createUser(userPrefix + 'Viewer', USER);
    createUser(userPrefix + 'Outsider', USER);
    Workspace__c ws = createWorkspace(owner, keyPrefix);
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member'),
          new MembershipService.NewMember(ws.Id, viewer.Id, 'Viewer')
        }
      );
    }
    syncMemberGroups(
      new Map<Id, Workspace_Member__c>(
          [
            SELECT Id
            FROM Workspace_Member__c
            WHERE Workspace__c = :ws.Id
            WITH SYSTEM_MODE
          ]
        )
        .keySet()
    );
    return createProject(owner, ws.Id, keyPrefix);
  }
}
