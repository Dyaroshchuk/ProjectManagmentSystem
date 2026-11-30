/**
 * @description Project use cases. For now: create projects from a template (POST
 * /v1/projects, onboarding). Only the workspace Owner and Admins may create projects.
 *
 * The Project trigger enforces the prefix rules and creates each workflow (rule 1); this
 * service only tells it which template to copy, keyed by Prefix_Unique_Key__c because the
 * IDs don't exist before the insert.
 */
public with sharing class ProjectService {
  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static ProjectService instance {
    get {
      if (instance == null) {
        instance = new ProjectService();
      }
      return instance;
    }
    private set;
  }

  /** @description A project to create. */
  public class NewProject {
    /** @description Workspace of the project. */
    public Id workspaceId;
    /** @description Project name. */
    public String name;
    /** @description Work item key prefix, e.g. PRJ (upper-cased by the trigger). */
    public String keyPrefix;
    /** @description Optional description. */
    public String description;
    /** @description Workflow template DeveloperName; blank for the default. */
    public String templateKey;
  }

  /**
   * @description Creates projects, each with a workflow copied from its template.
   * @param requests projects to create
   * @return the new projects, in request order
   * @throws ForbiddenException if the caller doesn't manage every workspace
   * @throws PmimpException VALIDATION from the trigger: prefix format, prefix taken,
   * unknown template
   */
  public List<Project__c> createProjects(List<NewProject> requests) {
    List<Project__c> projects = new List<Project__c>();
    if (requests == null || requests.isEmpty()) {
      return projects;
    }
    Set<Id> workspaceIds = new Set<Id>();
    Map<String, String> templateByPrefixKey = new Map<String, String>();
    for (NewProject request : requests) {
      workspaceIds.add(request.workspaceId);
      templateByPrefixKey.put(
        ProjectTriggerHandler.prefixUniqueKey(
          request.workspaceId,
          request.keyPrefix
        ),
        request.templateKey
      );
      projects.add(
        new Project__c(
          Workspace__c = request.workspaceId,
          Name = request.name,
          Key_Prefix__c = request.keyPrefix,
          Description__c = request.description
        )
      );
    }
    PermissionService.instance.requireRole(
      workspaceIds,
      PermissionService.MANAGER_ROLES
    );
    WorkflowService.instance.requestTemplates(templateByPrefixKey);
    try {
      Database.insert(projects, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    } finally {
      WorkflowService.instance.clearTemplateRequests();
    }
    return projects;
  }
}
