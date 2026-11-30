/**
 * @description Invariants of Project__c, however it is saved:
 * - Key_Prefix__c is trimmed and upper-cased, must match ^[A-Z][A-Z0-9]{1,9}$, is unique
 *   per workspace (Prefix_Unique_Key__c = WorkspaceId:PREFIX) and never changes;
 * - every new project gets a workflow: the template ProjectService requested for it, or
 *   the default template ({@link WorkflowService#createWorkflowsForNewProjects}).
 * Errors are [VALIDATION] on the record, so the whole insert rolls back.
 */
public with sharing class ProjectTriggerHandler extends TriggerHandler {
  private static final Pattern PREFIX_FORMAT = Pattern.compile(
    '^[A-Z][A-Z0-9]{1,9}$'
  );

  /**
   * @description The stored form of a key prefix: trimmed, upper case.
   * @param prefix prefix as entered
   * @return normalized prefix, or null
   */
  public static String normalizePrefix(String prefix) {
    return prefix == null ? null : prefix.trim().toUpperCase();
  }

  /**
   * @description Prefix_Unique_Key__c of a project.
   * @param workspaceId workspace
   * @param prefix key prefix as entered
   * @return WorkspaceId:PREFIX
   */
  public static String prefixUniqueKey(Id workspaceId, String prefix) {
    return workspaceId + ':' + normalizePrefix(prefix);
  }

  /**
   * @description Normalizes and checks prefixes and stamps the unique key.
   * @param newRecords new projects
   */
  public override void beforeInsert(List<SObject> newRecords) {
    Map<String, Project__c> projectByKey = new Map<String, Project__c>();
    for (Project__c project : (List<Project__c>) newRecords) {
      project.Key_Prefix__c = normalizePrefix(project.Key_Prefix__c);
      if (
        project.Key_Prefix__c == null ||
        !PREFIX_FORMAT.matcher(project.Key_Prefix__c).matches()
      ) {
        project.Key_Prefix__c.addError(
          error(Label.PMIMP_Error_Prefix_Invalid, project.Key_Prefix__c)
        );
        continue;
      }
      String key = prefixUniqueKey(project.Workspace__c, project.Key_Prefix__c);
      project.Prefix_Unique_Key__c = key;
      if (projectByKey.containsKey(key)) {
        prefixTaken(project);
      } else {
        projectByKey.put(key, project);
      }
    }
    rejectPrefixesInUse(projectByKey);
  }

  /**
   * @description Keeps the prefix and its unique key as they were.
   * @param newRecords projects after the change
   * @param oldMap projects before the change
   */
  public override void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    for (Project__c project : (List<Project__c>) newRecords) {
      Project__c old = (Project__c) oldMap.get(project.Id);
      // equals(): Apex == ignores case, and "prj" must not pass as "PRJ" unnoticed.
      if (!old.Key_Prefix__c.equals(normalizePrefix(project.Key_Prefix__c))) {
        project.Key_Prefix__c.addError(
          ErrorCodes.format(
            ErrorCodes.VALIDATION,
            Label.PMIMP_Error_Prefix_Immutable
          )
        );
      }
      project.Key_Prefix__c = old.Key_Prefix__c;
      project.Prefix_Unique_Key__c = old.Prefix_Unique_Key__c;
    }
  }

  /**
   * @description Gives the new projects their workflows.
   * @param newMap new projects
   */
  public override void afterInsert(Map<Id, SObject> newMap) {
    ActivityPublisher.instance.publishChanges(newMap.values(), null);
    List<Project__c> projects = (List<Project__c>) newMap.values();
    try {
      WorkflowService.instance.createWorkflowsForNewProjects(projects);
    } catch (PmimpException e) {
      for (Project__c project : projects) {
        project.addError(ErrorCodes.format(e.getCode(), e.getMessage()));
      }
    }
  }

  // SYSTEM_MODE: an invariant (decision 1.6). The unique index on Prefix_Unique_Key__c
  // stays the backstop for projects this user can't see or concurrent inserts.
  private static void rejectPrefixesInUse(
    Map<String, Project__c> projectByKey
  ) {
    Set<String> keys = projectByKey.keySet();
    for (Project__c existing : [
      SELECT Prefix_Unique_Key__c
      FROM Project__c
      WHERE Prefix_Unique_Key__c IN :keys
      WITH SYSTEM_MODE
    ]) {
      prefixTaken(projectByKey.get(existing.Prefix_Unique_Key__c));
    }
  }

  private static void prefixTaken(Project__c project) {
    project.Key_Prefix__c.addError(
      error(Label.PMIMP_Error_Prefix_Taken, project.Key_Prefix__c)
    );
  }

  private static String error(String template, String prefix) {
    return ErrorCodes.format(
      ErrorCodes.VALIDATION,
      String.format(template, new List<Object>{ prefix })
    );
  }

  /**
   * @description Logs project changes (archive, restore, rename).
   * @param newMap projects after the change
   * @param oldMap projects before the change
   */
  public override void afterUpdate(
    Map<Id, SObject> newMap,
    Map<Id, SObject> oldMap
  ) {
    ActivityPublisher.instance.publishChanges(newMap.values(), oldMap);
  }
}
