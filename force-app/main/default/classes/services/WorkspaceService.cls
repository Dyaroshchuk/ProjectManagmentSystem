/**
 * @description Workspace use cases. Creating a workspace requires the
 * {@code PMIMP_Create_Workspace} custom permission (permission set
 * PMIMP_Workspace_Creator); the insert runs in USER_MODE, so object and field access are
 * enforced too. Owner membership and groups follow from the Workspace trigger.
 */
public with sharing class WorkspaceService {
  /** @description Custom permission required to create workspaces. */
  public static final String CREATE_PERMISSION = 'PMIMP_Create_Workspace';

  /**
   * @description Service instance; tests may replace it with a stub.
   */
  @TestVisible
  public static WorkspaceService instance {
    get {
      if (instance == null) {
        instance = new WorkspaceService();
      }
      return instance;
    }
    private set;
  }

  /**
   * @description Creates workspaces owned by the running user (bulk).
   * @param requests names and descriptions
   * @return the created workspaces
   * @throws ForbiddenException without the create permission
   * @throws ValidationException when a name is blank (details: rowIndex)
   */
  public List<Workspace__c> createWorkspaces(List<NewWorkspace> requests) {
    if (!FeatureManagement.checkPermission(CREATE_PERMISSION)) {
      throw new ForbiddenException(
        System.Label.PMIMP_Error_Create_Workspace_Forbidden
      );
    }
    List<Workspace__c> workspaces = new List<Workspace__c>();
    if (requests == null) {
      return workspaces;
    }
    for (Integer i = 0; i < requests.size(); i++) {
      NewWorkspace request = requests[i];
      if (request == null || String.isBlank(request.name)) {
        throw new ValidationException(
            System.Label.PMIMP_Error_Workspace_Name_Required
          )
          .withField('name')
          .withDetails(new Map<String, Object>{ 'rowIndex' => i });
      }
      workspaces.add(
        new Workspace__c(
          Name = request.name.trim(),
          Description__c = request.description
        )
      );
    }
    Database.insert(workspaces, System.AccessLevel.USER_MODE);
    return workspaces;
  }

  /**
   * @description Input for a new workspace.
   */
  public class NewWorkspace {
    /** @description Workspace name (required, max 80 characters). */
    public String name;
    /** @description Optional description. */
    public String description;

    /**
     * @description Creates a request.
     * @param name workspace name
     * @param description optional description
     */
    public NewWorkspace(String name, String description) {
      this.name = name;
      this.description = description;
    }
  }
}
