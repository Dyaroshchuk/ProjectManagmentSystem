/**
 * @description Workflow use cases: give new projects a workflow from a template, read a
 * project's workflow, and save a new definition or switch template (one operation: the
 * new definition replaces the old one).
 *
 * Saving checks the caller is the workspace Owner or an Admin, compares the version the
 * client loaded (CONFLICT when someone saved in between), and moves items off removed
 * statuses using the request's statusMapping (STATUS_IN_USE without one). Few affected
 * items are saved in the request; many go to {@link StatusRemapBatch}.
 *
 * The Workflow trigger guarantees a valid definition and the version bump (rule 1). The
 * service also validates first, only to return every problem at once (details.errors).
 */
public with sharing class WorkflowService {
  /** @description Up to this many affected items are saved in the request. */
  @TestVisible
  private static Integer syncRemapLimit = 1000;

  // Templates ProjectService chose for projects it is about to insert, by
  // Prefix_Unique_Key__c (known before the insert, unlike the ID).
  private static final Map<String, String> REQUESTED_TEMPLATES = new Map<String, String>();

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static WorkflowService instance {
    get {
      if (instance == null) {
        instance = new WorkflowService();
      }
      return instance;
    }
    private set;
  }

  /** @description A workflow save: a definition or a template, never both. */
  public class SaveRequest {
    /** @description Project whose workflow changes. */
    public Id projectId;
    /** @description Version the client loaded (WorkflowDto.version). */
    public Integer version;
    /** @description New definition; or null when switching template. */
    public WorkflowDefinition definition;
    /** @description Template to switch to; or null when sending a definition. */
    public String templateKey;
    /** @description New status per removed status that items still use. */
    public Map<String, String> statusMapping;
  }

  /**
   * @description Records the templates of projects about to be inserted; the Project
   * trigger picks them up. Call {@link #clearTemplateRequests()} after the insert.
   * @param templateKeyByPrefixKey template per Prefix_Unique_Key__c
   */
  public void requestTemplates(Map<String, String> templateKeyByPrefixKey) {
    REQUESTED_TEMPLATES.putAll(templateKeyByPrefixKey);
  }

  /**
   * @description Forgets requested templates that weren't used.
   */
  public void clearTemplateRequests() {
    REQUESTED_TEMPLATES.clear();
  }

  /**
   * @description Workflows of just-inserted projects, from the requested template or the
   * default one. Called by the Project trigger.
   * @param projects new projects with Prefix_Unique_Key__c
   * @return the new workflows
   * @throws ValidationException for an unknown template
   */
  public List<Workflow__c> createWorkflowsForNewProjects(
    List<Project__c> projects
  ) {
    Map<Id, String> templateKeyByProjectId = new Map<Id, String>();
    for (Project__c project : projects) {
      templateKeyByProjectId.put(
        project.Id,
        REQUESTED_TEMPLATES.remove(project.Prefix_Unique_Key__c)
      );
    }
    return createWorkflows(templateKeyByProjectId);
  }

  /**
   * @description Creates the workflow of new projects by copying a template (the default
   * template when the key is blank).
   * @param templateKeyByProjectId template DeveloperName per project, may be blank
   * @return the new workflows
   * @throws ValidationException for an unknown template
   */
  public List<Workflow__c> createWorkflows(
    Map<Id, String> templateKeyByProjectId
  ) {
    List<Workflow__c> workflows = new List<Workflow__c>();
    for (Id projectId : templateKeyByProjectId.keySet()) {
      Workflow_Template__mdt template = WorkflowTemplateSelector.instance.require(
        templateKeyByProjectId.get(projectId)
      );
      workflows.add(
        new Workflow__c(
          Project__c = projectId,
          Definition__c = template.Definition__c,
          Template_Key__c = template.DeveloperName
        )
      );
    }
    try {
      Database.insert(workflows, System.AccessLevel.USER_MODE);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    }
    return workflows;
  }

  /**
   * @description A project's workflow.
   * @param projectId project
   * @return the workflow
   * @throws NotFoundException if the project has no workflow the caller can see
   */
  public WorkflowDto getWorkflow(Id projectId) {
    List<Workflow__c> workflows = WorkflowSelector.instance.selectByProjectIds(
      new Set<Id>{ projectId }
    );
    if (workflows.isEmpty()) {
      throw notFound(projectId);
    }
    return WorkflowDto.fromRecord(workflows[0]);
  }

  /**
   * @description A project's workflow for the workflow editor: with canEdit for Owners and
   * Admins.
   * @param projectId project
   * @return the workflow
   * @throws NotFoundException if the project has no workflow the caller can see
   */
  public WorkflowDto getWorkflowForEditing(Id projectId) {
    List<Workflow__c> workflows = WorkflowSelector.instance.selectByProjectIds(
      new Set<Id>{ projectId }
    );
    if (workflows.isEmpty()) {
      throw notFound(projectId);
    }
    WorkflowDto dto = WorkflowDto.fromRecord(workflows[0]);
    Id workspaceId = workflows[0].Project__r.Workspace__c;
    dto.canEdit = PermissionService.MANAGER_ROLES.contains(
      PermissionService.instance.getRoles(new Set<Id>{ workspaceId })
        .get(workspaceId)
    );
    return dto;
  }

  /**
   * @description Saves a new definition or switches template, then moves affected items.
   * @param request project, loaded version, definition or template, status mapping
   * @return the saved workflow (new version; remapInProgress when a batch moves items)
   * @throws ValidationException incomplete request, invalid definition (details.errors),
   * unknown template, or a mapping to a status the new workflow lacks
   * @throws NotFoundException if the caller can't see the project
   * @throws ForbiddenException if the caller isn't the workspace Owner or an Admin
   * @throws ConflictException CONFLICT for a stale version (details.currentVersion);
   * STATUS_IN_USE for removed statuses in use without a mapping (details.statuses)
   */
  public WorkflowDto saveWorkflow(SaveRequest request) {
    requireComplete(request);
    Workflow__c current = lockWorkflow(request.projectId);
    PermissionService.instance.requireRole(
      new Set<Id>{ current.Project__r.Workspace__c },
      PermissionService.MANAGER_ROLES
    );
    if (current.Version__c != request.version) {
      throw (ConflictException) new ConflictException(
          Label.PMIMP_Error_Workflow_Stale
        )
        .withField('version')
        .withDetails(
          new Map<String, Object>{
            'currentVersion' => current.Version__c?.intValue()
          }
        );
    }
    WorkflowDefinition next = request.definition;
    if (next == null) {
      next = WorkflowDefinition.parse(
        WorkflowTemplateSelector.instance.require(request.templateKey)
          .Definition__c
      );
    }
    next.requireValid();
    StatusRemapPlan plan = new StatusRemapPlan(
        WorkflowDefinition.parse(current.Definition__c),
        next
      )
      .forItems(itemCountByStatus(request.projectId), request.statusMapping);

    Workflow__c changes = new Workflow__c(
      Id = current.Id,
      Definition__c = next.serialize()
    );
    if (request.templateKey != null) {
      changes.Template_Key__c = request.templateKey;
    }
    Boolean queued;
    try {
      Database.update(changes, System.AccessLevel.USER_MODE);
      queued = remapItems(request.projectId, plan);
    } catch (DmlException e) {
      throw ErrorDto.toPmimpException(e);
    }
    WorkflowDto saved = getWorkflow(request.projectId);
    saved.remapInProgress = queued;
    return saved;
  }

  private static void requireComplete(SaveRequest request) {
    if (
      request == null ||
      request.projectId == null ||
      request.version == null ||
      (request.definition == null) == String.isBlank(request.templateKey)
    ) {
      throw (ValidationException) new ValidationException(
          Label.PMIMP_Error_Workflow_Request_Invalid
        )
        .withField('definition');
    }
  }

  // Locks the workflow so two saves of the same version can't both pass the version check.
  // Inline, not in the selector: FOR UPDATE can't be combined with ORDER BY.
  private static Workflow__c lockWorkflow(Id projectId) {
    List<Workflow__c> workflows = [
      SELECT Id, Project__c, Project__r.Workspace__c, Definition__c, Version__c
      FROM Workflow__c
      WHERE Project__c = :projectId
      WITH USER_MODE
      FOR UPDATE
    ];
    if (workflows.isEmpty()) {
      throw notFound(projectId);
    }
    return workflows[0];
  }

  // Number of items (archived ones too: they keep their status) per status key.
  private static Map<String, Integer> itemCountByStatus(Id projectId) {
    Map<String, Integer> countByKey = new Map<String, Integer>();
    for (AggregateResult row : [
      SELECT Status_Key__c key, COUNT(Id) itemCount
      FROM Work_Item__c
      WHERE Project__c = :projectId
      WITH USER_MODE
      GROUP BY Status_Key__c
    ]) {
      countByKey.put((String) row.get('key'), (Integer) row.get('itemCount'));
    }
    return countByKey;
  }

  // Saves affected items now, or queues the batch; returns true when queued.
  private static Boolean remapItems(Id projectId, StatusRemapPlan plan) {
    if (plan.affectedItems == 0) {
      return false;
    }
    Set<String> keys = plan.affectedKeys();
    StatusRemapBatch job = new StatusRemapBatch(
      projectId,
      plan.newKeyByOldKey,
      keys
    );
    if (plan.affectedItems > syncRemapLimit) {
      Database.executeBatch(job, 200);
      return true;
    }
    List<Work_Item__c> items = [
      SELECT Id, Status_Key__c
      FROM Work_Item__c
      WHERE Project__c = :projectId AND Status_Key__c IN :keys
      WITH USER_MODE
    ];
    job.saveAll(items);
    return false;
  }

  private static NotFoundException notFound(Id projectId) {
    return (NotFoundException) new NotFoundException(
        Label.PMIMP_Error_Workflow_Not_Found
      )
      .withDetails(new Map<String, Object>{ 'projectId' => projectId });
  }
}
