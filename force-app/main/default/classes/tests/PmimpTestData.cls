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

  /** Runs the group-apply step that GroupSyncQueueable would chain (tests can't chain). */
  public static void runChainedGroupSync() {
    GroupSyncQueueable next = GroupSyncQueueable.chainedJob;
    Assert.isNotNull(
      next,
      'GroupSyncQueueable should have chained the apply step'
    );
    GroupSyncQueueable.chainedJob = null;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      next.execute(null);
    }
  }
}
