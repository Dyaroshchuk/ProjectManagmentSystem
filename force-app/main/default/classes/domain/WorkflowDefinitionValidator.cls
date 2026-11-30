/**
 * @description The rules of a valid {@link WorkflowDefinition}. Collects every problem as a
 * user-facing message (Custom Labels) so an editor can show them all at once. Pure logic.
 */
public with sharing class WorkflowDefinitionValidator {
  private static final Pattern KEY_FORMAT = Pattern.compile(
    '^[A-Z][A-Z0-9_]{0,39}$'
  );

  private final WorkflowDefinition definition;
  private final List<String> errors = new List<String>();
  // Category by key, for statuses with a valid, first-seen key.
  private final Map<String, String> categoryByKey = new Map<String, String>();

  /**
   * @description Validator for one definition.
   * @param definition workflow to check
   */
  public WorkflowDefinitionValidator(WorkflowDefinition definition) {
    this.definition = definition;
  }

  /**
   * @description Runs every rule.
   * @return problems; empty when valid
   */
  public List<String> validate() {
    if (definition.schemaVersion != WorkflowDefinition.CURRENT_SCHEMA_VERSION) {
      addError(
        Label.PMIMP_Error_Workflow_Schema_Version,
        definition.schemaVersion,
        null
      );
    }
    if (definition.statuses == null || definition.statuses.isEmpty()) {
      errors.add(Label.PMIMP_Error_Workflow_No_Statuses);
      return errors;
    }
    for (WorkflowDefinition.Status status : definition.statuses) {
      validateStatus(status);
    }
    if (!categoryByKey.values().contains(WorkflowDefinition.DONE)) {
      errors.add(Label.PMIMP_Error_Workflow_No_Done);
    }
    validateDefaultStatus();
    validateTransitions();
    return errors;
  }

  private void validateStatus(WorkflowDefinition.Status status) {
    String key = status?.key;
    if (key == null || !KEY_FORMAT.matcher(key).matches()) {
      addError(Label.PMIMP_Error_Workflow_Invalid_Key, key, null);
      return;
    }
    if (categoryByKey.containsKey(key)) {
      addError(Label.PMIMP_Error_Workflow_Duplicate_Key, key, null);
      return;
    }
    categoryByKey.put(key, status.category);
    if (String.isBlank(status.label)) {
      addError(Label.PMIMP_Error_Workflow_Label_Required, key, null);
    }
    if (!WorkflowDefinition.CATEGORIES.contains(status.category)) {
      addError(
        Label.PMIMP_Error_Workflow_Invalid_Category,
        key,
        status.category
      );
    }
  }

  private void validateDefaultStatus() {
    String key = definition.defaultStatus;
    if (!categoryByKey.containsKey(key)) {
      addError(Label.PMIMP_Error_Workflow_Default_Missing, key, null);
    } else if (categoryByKey.get(key) == WorkflowDefinition.DONE) {
      addError(Label.PMIMP_Error_Workflow_Default_Done, key, null);
    }
  }

  // A source status with no targets allows no moves, so it has nothing to check.
  private void validateTransitions() {
    Map<String, List<String>> transitions = definition.transitions;
    for (
      String fromKey : transitions == null
        ? new Set<String>()
        : transitions.keySet()
    ) {
      List<String> targets = transitions.get(fromKey);
      for (String toKey : targets == null ? new List<String>() : targets) {
        if (
          !categoryByKey.containsKey(fromKey) ||
          !categoryByKey.containsKey(toKey)
        ) {
          addError(
            Label.PMIMP_Error_Workflow_Unknown_Transition,
            fromKey,
            toKey
          );
        }
      }
    }
  }

  private void addError(String template, Object first, Object second) {
    errors.add(String.format(template, new List<Object>{ first, second }));
  }
}
