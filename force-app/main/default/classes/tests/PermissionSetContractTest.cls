/**
 * Guards the permission set design (HLD/LLD section 6): what each PMIMP permission set
 * grants and, as importantly, what it must not grant.
 */
@IsTest
private class PermissionSetContractTest {
  private static ObjectPermissions objectAccess(
    String permSet,
    String objectName
  ) {
    List<ObjectPermissions> perms = [
      SELECT
        PermissionsCreate,
        PermissionsRead,
        PermissionsEdit,
        PermissionsDelete,
        PermissionsViewAllRecords
      FROM ObjectPermissions
      WHERE Parent.Name = :permSet AND SobjectType = :objectName
      WITH SYSTEM_MODE
    ];
    return perms.isEmpty() ? null : perms[0];
  }

  private static FieldPermissions fieldAccess(String permSet, String field) {
    List<FieldPermissions> perms = [
      SELECT PermissionsRead, PermissionsEdit
      FROM FieldPermissions
      WHERE Parent.Name = :permSet AND Field = :field
      WITH SYSTEM_MODE
    ];
    return perms.isEmpty() ? null : perms[0];
  }

  private static Boolean hasCustomPermission(
    String permSet,
    String customPermission
  ) {
    CustomPermission cp = [
      SELECT Id
      FROM CustomPermission
      WHERE DeveloperName = :customPermission
      WITH SYSTEM_MODE
    ];
    return [
        SELECT COUNT()
        FROM SetupEntityAccess
        WHERE Parent.Name = :permSet AND SetupEntityId = :cp.Id
        WITH SYSTEM_MODE
      ] > 0;
  }

  private static Boolean hasClassAccess(String permSet, String className) {
    ApexClass cls = [
      SELECT Id
      FROM ApexClass
      WHERE Name = :className AND NamespacePrefix = NULL
      WITH SYSTEM_MODE
    ];
    return [
        SELECT COUNT()
        FROM SetupEntityAccess
        WHERE Parent.Name = :permSet AND SetupEntityId = :cls.Id
        WITH SYSTEM_MODE
      ] > 0;
  }

  @IsTest
  static void userCanCallTheLwcControllers() {
    for (
      String controller : new List<String>{
        'ActivityController',
        'BoardController',
        'WorkItemController',
        'WorkflowController'
      }
    ) {
      Assert.isTrue(hasClassAccess('PMIMP_User', controller), controller);
    }
  }

  @IsTest
  static void userHasBusinessObjectsButNoWorkspaceCreate() {
    ObjectPermissions workspace = objectAccess('PMIMP_User', 'Workspace__c');
    Assert.isTrue(workspace.PermissionsRead && workspace.PermissionsEdit);
    Assert.isFalse(
      workspace.PermissionsCreate,
      'creating workspaces needs PMIMP_Workspace_Creator'
    );
    for (
      String obj : new List<String>{
        'Workspace_Member__c',
        'Project__c',
        'Workflow__c',
        'Work_Item__c'
      }
    ) {
      ObjectPermissions p = objectAccess('PMIMP_User', obj);
      Assert.isTrue(
        p.PermissionsCreate && p.PermissionsRead && p.PermissionsEdit,
        obj
      );
      Assert.isFalse(p.PermissionsDelete, obj + ': soft delete only');
      Assert.isFalse(
        p.PermissionsViewAllRecords,
        obj + ': access comes from sharing'
      );
    }
    ObjectPermissions activity = objectAccess('PMIMP_User', 'Activity_Log__c');
    Assert.isTrue(activity.PermissionsRead);
    Assert.isFalse(
      activity.PermissionsCreate || activity.PermissionsEdit,
      'activity is written by the subscriber'
    );
    Assert.isNull(
      objectAccess('PMIMP_User', 'Log__c'),
      'technical log is for app admins'
    );
  }

  @IsTest
  static void userCannotSeeKeyCounterNorEditSystemFields() {
    Assert.isNull(
      fieldAccess('PMIMP_User', 'Project__c.Last_Item_Number__c'),
      'KeyService only'
    );
    for (
      String field : new List<String>{
        'Work_Item__c.Status_Category__c',
        'Workflow__c.Version__c',
        'Workflow__c.Schema_Version__c',
        'Work_Item__c.Unique_Key__c',
        'Work_Item__c.Workspace__c',
        'Work_Item__c.Reporter__c',
        'Workspace__c.Admins_Group_Id__c',
        'Workspace_Member__c.Unique_Key__c',
        'Project__c.Prefix_Unique_Key__c'
      }
    ) {
      FieldPermissions p = fieldAccess('PMIMP_User', field);
      Assert.isTrue(p.PermissionsRead, field + ' readable');
      Assert.isFalse(
        p.PermissionsEdit,
        field + ' is maintained by the domain layer'
      );
    }
    Assert.isTrue(
      fieldAccess('PMIMP_User', 'Work_Item__c.Title__c').PermissionsEdit
    );
  }

  @IsTest
  static void creatorAddsWorkspaceCreate() {
    Assert.isTrue(
      objectAccess('PMIMP_Workspace_Creator', 'Workspace__c').PermissionsCreate
    );
    Assert.isTrue(
      hasCustomPermission(
        'PMIMP_Workspace_Creator',
        WorkspaceService.CREATE_PERMISSION
      )
    );
  }

  @IsTest
  static void appAdminReadsLogsButDoesNotBypass() {
    ObjectPermissions logs = objectAccess('PMIMP_App_Admin', 'Log__c');
    Assert.isTrue(logs.PermissionsRead && logs.PermissionsViewAllRecords);
    Assert.isFalse(logs.PermissionsEdit);
    // Decision 1.4: bypass is its own permission set, so admins who use the app keep
    // validation and sharing.
    Assert.isFalse(
      hasCustomPermission('PMIMP_App_Admin', BypassService.BYPASS_PERMISSION)
    );
    Assert.isFalse(
      hasCustomPermission('PMIMP_User', BypassService.BYPASS_PERMISSION)
    );
  }

  @IsTest
  static void bypassSetGrantsOnlyTheBypass() {
    Assert.isTrue(
      hasCustomPermission(
        'PMIMP_Bypass_Automation',
        BypassService.BYPASS_PERMISSION
      )
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM ObjectPermissions
        WHERE Parent.Name = 'PMIMP_Bypass_Automation'
        WITH SYSTEM_MODE
      ],
      'no object access, only the custom permission'
    );
  }

  @IsTest
  static void apiAccessEnablesApi() {
    PermissionSet api = [
      SELECT PermissionsApiEnabled
      FROM PermissionSet
      WHERE Name = 'PMIMP_API_Access'
      WITH SYSTEM_MODE
    ];
    Assert.isTrue(api.PermissionsApiEnabled);
  }
}
