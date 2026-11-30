/**
 * @description A project's workflow: the JSON stored in Workflow__c.Definition__c and
 * Workflow_Template__mdt.Definition__c, as a typed model. Answers the questions the domain
 * asks (is this move allowed, which category is this status, where do new or reopened
 * items go) and checks that a definition is valid. Pure logic, no SOQL or DML.
 *
 * Format (schemaVersion 1):
 * { "schemaVersion": 1, "defaultStatus": "TODO",
 *   "statuses": [ { "key": "TODO", "label": "To Do", "category": "NOT_STARTED",
 *                   "order": 1, "color": "#9AA5B1" }, ... ],
 *   "transitions": { "TODO": ["IN_PROGRESS"], ... } }   // optional
 *
 * Without "transitions" every move is allowed. With it, a status that has no entry has no
 * outgoing moves. Staying in the same status (a reorder) is always allowed.
 */
public with sharing class WorkflowDefinition {
  /** @description Format version this class reads and writes. */
  public static final Integer CURRENT_SCHEMA_VERSION = 1;
  /** @description Category of statuses where work hasn't started. */
  public static final String NOT_STARTED = 'NOT_STARTED';
  /** @description Category of statuses where work is under way. */
  public static final String IN_PROGRESS = 'IN_PROGRESS';
  /** @description Category of finished statuses. */
  public static final String DONE = 'DONE';
  /** @description All status categories. */
  public static final Set<String> CATEGORIES = new Set<String>{
    NOT_STARTED,
    IN_PROGRESS,
    DONE
  };

  /** @description Format version of this definition. */
  @AuraEnabled
  public Integer schemaVersion;
  /** @description Status of new items. */
  @AuraEnabled
  public String defaultStatus;
  /** @description Board columns. */
  @AuraEnabled
  public List<Status> statuses;
  /** @description Allowed moves by source status; null allows every move. */
  @AuraEnabled
  public Map<String, List<String>> transitions;

  /** @description One status (board column). */
  public class Status {
    /** @description Stable key stored on items, e.g. IN_REVIEW. */
    @AuraEnabled
    public String key;
    /** @description Column title. */
    @AuraEnabled
    public String label;
    /** @description NOT_STARTED, IN_PROGRESS or DONE. */
    @AuraEnabled
    public String category;
    /** @description Column order, lowest first. */
    @AuraEnabled
    public Integer order;
    /** @description Column color, e.g. #2F80ED. */
    @AuraEnabled
    public String color;
  }

  /**
   * @description Parses a definition. Unknown attributes are ignored. Doesn't validate;
   * call {@link #validate()} or {@link #requireValid()}.
   * @param definitionJson workflow JSON
   * @return the definition
   * @throws ValidationException when the text is blank or not a JSON workflow object
   */
  public static WorkflowDefinition parse(String definitionJson) {
    if (String.isBlank(definitionJson)) {
      throw invalidJson();
    }
    try {
      WorkflowDefinition definition = (WorkflowDefinition) JSON.deserialize(
        definitionJson,
        WorkflowDefinition.class
      );
      if (definition == null) {
        throw invalidJson();
      }
      return definition;
    } catch (JSONException e) {
      throw invalidJson();
    } catch (TypeException e) {
      throw invalidJson();
    }
  }

  /**
   * @description Serializes the definition; a missing "transitions" stays missing.
   * @return workflow JSON
   */
  public String serialize() {
    return JSON.serialize(this, true);
  }

  /**
   * @description Whether an item may move between two statuses.
   * @param fromKey current status
   * @param toKey requested status
   * @return true when both statuses exist and the move is allowed
   */
  public Boolean isTransitionAllowed(String fromKey, String toKey) {
    if (getStatus(fromKey) == null || getStatus(toKey) == null) {
      return false;
    }
    if (fromKey.equals(toKey) || transitions == null) {
      return true;
    }
    List<String> targets = transitions.get(fromKey);
    return targets != null && targets.contains(toKey);
  }

  /**
   * @description Category of a status.
   * @param key status key
   * @return NOT_STARTED, IN_PROGRESS, DONE, or null for an unknown key
   */
  public String getCategory(String key) {
    Status status = getStatus(key);
    return status?.category;
  }

  /**
   * @description Status of new items.
   * @return status key
   */
  public String getDefaultStatus() {
    return defaultStatus;
  }

  /**
   * @description Where a reopened parent goes: the first IN_PROGRESS status in column
   * order, or the default status when there is none.
   * @return status key
   */
  public String firstInProgressStatus() {
    for (Status status : orderedStatuses()) {
      if (status.category == IN_PROGRESS) {
        return status.key;
      }
    }
    return defaultStatus;
  }

  /**
   * @description Status with this key.
   * @param key status key
   * @return the status, or null
   */
  public Status getStatus(String key) {
    for (Status status : statusList()) {
      if (key != null && key.equals(status?.key)) {
        return status;
      }
    }
    return null;
  }

  /**
   * @description Keys of all statuses.
   * @return status keys
   */
  public Set<String> getStatusKeys() {
    Set<String> keys = new Set<String>();
    for (Status status : statusList()) {
      if (status?.key != null) {
        keys.add(status.key);
      }
    }
    return keys;
  }

  /**
   * @description Statuses in column order (by "order"; statuses without one go last).
   * @return ordered statuses
   */
  public List<Status> orderedStatuses() {
    List<Status> ordered = new List<Status>();
    for (Status status : statusList()) {
      if (status != null) {
        ordered.add(status);
      }
    }
    ordered.sort(new ByOrder());
    return ordered;
  }

  /**
   * @description Checks the definition: schema version; at least one status; keys match
   * ^[A-Z][A-Z0-9_]{0,39}$ and are unique; labels present; known categories; at least one
   * DONE status; the default status exists and isn't DONE; transitions use existing keys.
   * @return problems as user-facing messages; empty when valid
   */
  public List<String> validate() {
    return new WorkflowDefinitionValidator(this).validate();
  }

  /**
   * @description Throws when the definition is invalid.
   * @throws ValidationException code VALIDATION, field "definition", message = the first
   * problem, details {"errors": [all problems]}
   */
  public void requireValid() {
    List<String> errors = validate();
    if (!errors.isEmpty()) {
      throw (ValidationException) new ValidationException(errors[0])
        .withField('definition')
        .withDetails(new Map<String, Object>{ 'errors' => errors });
    }
  }

  private List<Status> statusList() {
    return statuses == null ? new List<Status>() : statuses;
  }

  private static ValidationException invalidJson() {
    return (ValidationException) new ValidationException(
        Label.PMIMP_Error_Workflow_Invalid_Json
      )
      .withField('definition');
  }

  // Column order; statuses without an order go last.
  private class ByOrder implements Comparator<Status> {
    /**
     * @description Compares two statuses by column order.
     * @param a first status
     * @param b second status
     * @return negative, zero or positive
     */
    public Integer compare(Status a, Status b) {
      Integer left = a.order == null ? 2147483647 : a.order;
      Integer right = b.order == null ? 2147483647 : b.order;
      return left == right ? 0 : (left < right ? -1 : 1);
    }
  }
}
