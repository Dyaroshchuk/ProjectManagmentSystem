/**
 * @description Turns record changes into activity-log changes. Which fields count comes
 * from Tracked_Field__mdt; an insert of a tracked object is always "Created".
 *
 * Actions: the field's Action_Override__c (Status_Changed, Moved, Assigned...), else
 * Archived / Restored for Is_Archived__c, else Updated. A position change in the same save
 * as a status change is not logged on its own (the column move is the Status_Changed).
 *
 * Values are text: date-times ISO 8601 UTC, everything cut to 32,768 characters. Each
 * change carries its workspace (sharing), project and work item (timelines). The event
 * and the Activity_Log__c rows come from task 4.2.
 */
public with sharing class ActivityTracker {
  /** @description Longest value kept (Old_Value__c / New_Value__c length). */
  public static final Integer MAX_VALUE_LENGTH = 32768;
  /** @description Action of an insert. */
  public static final String CREATED = 'Created';
  /** @description Default action of a field change. */
  public static final String UPDATED = 'Updated';
  /** @description Action of a status change. */
  public static final String STATUS_CHANGED = 'Status_Changed';
  /** @description Action of a position change. */
  public static final String MOVED = 'Moved';

  private static final String ARCHIVE_FIELD = 'Is_Archived__c';

  // Object API name => tracked field API name => action override ('' = none).
  private static Map<String, Map<String, String>> trackedFields;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static ActivityTracker instance {
    get {
      if (instance == null) {
        instance = new ActivityTracker();
      }
      return instance;
    }
    private set;
  }

  /** @description One logged change. */
  public class Change {
    /** @description Work_Item, Workflow, Project or Workspace_Member. */
    public String objectType;
    /** @description Changed record. */
    public Id recordId;
    /** @description Its workspace (sharing). */
    public Id workspaceId;
    /** @description Its project, if any. */
    public Id projectId;
    /** @description Its work item, if any. */
    public Id workItemId;
    /** @description Created, Updated, Status_Changed, Moved, Assigned, Archived, Restored. */
    public String action;
    /** @description Changed field API name; null for Created. */
    public String fieldName;
    /** @description Value before. */
    public String oldValue;
    /** @description Value after. */
    public String newValue;
  }

  /**
   * @description Changes of a saved batch of one object type.
   * @param records records after the save (with the tracked fields and their parents)
   * @param oldMap records before the save; null for an insert
   * @return changes; empty for untracked objects
   */
  public List<Change> track(List<SObject> records, Map<Id, SObject> oldMap) {
    List<Change> changes = new List<Change>();
    if (records == null || records.isEmpty()) {
      return changes;
    }
    String objectName = String.valueOf(records[0].getSObjectType());
    Map<String, String> fields = trackedFields().get(objectName);
    if (fields == null) {
      return changes;
    }
    Map<Id, Id> workspaceByProject = objectName == 'Workflow__c'
      ? workspacesOfProjects(records)
      : new Map<Id, Id>();
    for (SObject record : records) {
      Change context = context(record, objectName, workspaceByProject);
      if (oldMap == null) {
        Change inserted = copyOf(context);
        inserted.action = CREATED;
        changes.add(inserted);
      } else {
        changes.addAll(fieldChanges(context, record, oldMap.get(record.Id)));
      }
    }
    return changes;
  }

  private static List<Change> fieldChanges(
    Change context,
    SObject record,
    SObject old
  ) {
    Map<String, String> fields = trackedFields()
      .get(String.valueOf(record.getSObjectType()));
    List<Change> changes = new List<Change>();
    Boolean statusChanged = false;
    for (String field : fields.keySet()) {
      String oldText = toText(old.get(field));
      String newText = toText(record.get(field));
      // equals(): Apex == ignores case, and a case change is a change.
      if (oldText == null ? newText == null : oldText.equals(newText)) {
        continue;
      }
      String action = actionOf(field, fields.get(field), newText);
      statusChanged = statusChanged || action == STATUS_CHANGED;
      Change change = copyOf(context);
      change.action = action;
      change.fieldName = field;
      change.oldValue = oldText;
      change.newValue = newText;
      changes.add(change);
    }
    if (statusChanged) {
      for (Integer i = changes.size() - 1; i >= 0; i--) {
        if (changes[i].action == MOVED) {
          changes.remove(i);
        }
      }
    }
    return changes;
  }

  private static String actionOf(
    String field,
    String actionOverride,
    String newText
  ) {
    if (String.isNotBlank(actionOverride)) {
      return actionOverride;
    }
    if (field == ARCHIVE_FIELD) {
      return newText == 'true' ? 'Archived' : 'Restored';
    }
    return UPDATED;
  }

  // Record, object type and the workspace / project / work item it belongs to.
  private static Change context(
    SObject record,
    String objectName,
    Map<Id, Id> workspaceByProject
  ) {
    Change change = new Change();
    change.objectType = objectName.removeEnd('__c');
    change.recordId = record.Id;
    switch on objectName {
      when 'Work_Item__c' {
        change.workspaceId = (Id) record.get('Workspace__c');
        change.projectId = (Id) record.get('Project__c');
        change.workItemId = record.Id;
      }
      when 'Project__c' {
        change.workspaceId = (Id) record.get('Workspace__c');
        change.projectId = record.Id;
      }
      when 'Workflow__c' {
        change.projectId = (Id) record.get('Project__c');
        change.workspaceId = workspaceByProject.get(change.projectId);
      }
      when else {
        change.workspaceId = (Id) record.get('Workspace__c');
      }
    }
    return change;
  }

  // A copy of the record context, for one change.
  private static Change copyOf(Change context) {
    Change change = new Change();
    change.objectType = context.objectType;
    change.recordId = context.recordId;
    change.workspaceId = context.workspaceId;
    change.projectId = context.projectId;
    change.workItemId = context.workItemId;
    return change;
  }

  /**
   * @description A field value as log text: date-times ISO 8601 UTC, at most 32,768 chars.
   * @param value field value
   * @return text, or null
   */
  @TestVisible
  private static String toText(Object value) {
    if (value == null) {
      return null;
    }
    String text = value instanceof Datetime
      ? ((Datetime) value).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'')
      : String.valueOf(value);
    return text.abbreviate(MAX_VALUE_LENGTH);
  }

  // SYSTEM_MODE: the log must be complete whoever saves (decision 1.6).
  private static Map<Id, Id> workspacesOfProjects(List<SObject> records) {
    Set<Id> projectIds = new Set<Id>();
    for (SObject record : records) {
      projectIds.add((Id) record.get('Project__c'));
    }
    Map<Id, Id> workspaceByProject = new Map<Id, Id>();
    for (Project__c project : [
      SELECT Id, Workspace__c
      FROM Project__c
      WHERE Id IN :projectIds
      WITH SYSTEM_MODE
    ]) {
      workspaceByProject.put(project.Id, project.Workspace__c);
    }
    return workspaceByProject;
  }

  // Active Tracked_Field__mdt rows, once per transaction.
  private static Map<String, Map<String, String>> trackedFields() {
    if (trackedFields == null) {
      trackedFields = new Map<String, Map<String, String>>();
      for (Tracked_Field__mdt row : [
        SELECT
          Object__r.QualifiedApiName,
          Field__r.QualifiedApiName,
          Action_Override__c
        FROM Tracked_Field__mdt
        WHERE Is_Active__c = TRUE
        WITH SYSTEM_MODE
        LIMIT 500
      ]) {
        String objectName = row.Object__r.QualifiedApiName;
        if (!trackedFields.containsKey(objectName)) {
          trackedFields.put(objectName, new Map<String, String>());
        }
        trackedFields.get(objectName)
          .put(
            row.Field__r.QualifiedApiName,
            row.Action_Override__c == null ? '' : row.Action_Override__c
          );
      }
    }
    return trackedFields;
  }
}
