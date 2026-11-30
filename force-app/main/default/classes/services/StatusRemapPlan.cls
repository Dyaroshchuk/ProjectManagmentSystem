/**
 * @description What a workflow change does to a project's items, worked out before
 * anything is saved:
 * - items on a status the new workflow removes move to the status the request maps it to
 *   ({@code statusMapping}); without a mapping the change is refused (STATUS_IN_USE);
 * - items on a kept status whose category changed are saved again, so the Work Item
 *   trigger re-derives Status_Category__c.
 * Pure logic, no SOQL or DML.
 */
public with sharing class StatusRemapPlan {
  /** @description New status per removed status that items still use. */
  public final Map<String, String> newKeyByOldKey = new Map<String, String>();
  /** @description Kept statuses in use whose category changed. */
  public final Set<String> resyncKeys = new Set<String>();
  /** @description Items to save (moved or resynced). */
  public Integer affectedItems { get; private set; }

  private final WorkflowDefinition oldDefinition;
  private final WorkflowDefinition newDefinition;
  private Map<String, String> statusMapping;
  private final Map<String, Integer> unmappedCounts = new Map<String, Integer>();

  /**
   * @description Plan for a change between two workflows; call {@link #forItems}.
   * @param oldDefinition the saved workflow
   * @param newDefinition the requested workflow (already valid)
   */
  public StatusRemapPlan(
    WorkflowDefinition oldDefinition,
    WorkflowDefinition newDefinition
  ) {
    this.oldDefinition = oldDefinition;
    this.newDefinition = newDefinition;
    affectedItems = 0;
  }

  /**
   * @description Plans the project's items.
   * @param itemCountByKey number of items per status key in the project
   * @param statusMapping new status per removed status, may be null
   * @return this plan
   * @throws ConflictException STATUS_IN_USE when a removed status in use has no mapping
   * (details: statuses = item count per unmapped key, targets = [{key, label}] of the new
   * workflow)
   * @throws ValidationException when a mapping targets a status the new workflow lacks
   */
  public StatusRemapPlan forItems(
    Map<String, Integer> itemCountByKey,
    Map<String, String> statusMapping
  ) {
    this.statusMapping = statusMapping == null
      ? new Map<String, String>()
      : statusMapping;
    for (String key : itemCountByKey.keySet()) {
      if (key != null) {
        planKey(key, itemCountByKey.get(key));
      }
    }
    if (!unmappedCounts.isEmpty()) {
      throw (ConflictException) new ConflictException(
          String.format(
            Label.PMIMP_Error_Status_In_Use,
            new List<Object>{
              String.join(new List<String>(unmappedCounts.keySet()), ', ')
            }
          )
        )
        .withCode(ErrorCodes.STATUS_IN_USE)
        .withField('statusMapping')
        .withDetails(
          new Map<String, Object>{
            'statuses' => unmappedCounts,
            'targets' => targets()
          }
        );
    }
    return this;
  }

  /**
   * @description Status keys whose items must be saved.
   * @return removed (mapped) and resynced keys
   */
  public Set<String> affectedKeys() {
    Set<String> keys = new Set<String>(newKeyByOldKey.keySet());
    keys.addAll(resyncKeys);
    return keys;
  }

  // The new workflow's statuses, so a client can ask where items should go.
  private List<Map<String, String>> targets() {
    List<Map<String, String>> targets = new List<Map<String, String>>();
    for (WorkflowDefinition.Status status : newDefinition.orderedStatuses()) {
      targets.add(
        new Map<String, String>{ 'key' => status.key, 'label' => status.label }
      );
    }
    return targets;
  }

  private void planKey(String key, Integer itemCount) {
    if (newDefinition.getStatus(key) != null) {
      if (oldDefinition.getCategory(key) != newDefinition.getCategory(key)) {
        resyncKeys.add(key);
        affectedItems += itemCount;
      }
      return;
    }
    String target = statusMapping.get(key);
    if (target == null) {
      unmappedCounts.put(key, itemCount);
    } else if (newDefinition.getStatus(target) == null) {
      throw (ValidationException) new ValidationException(
          String.format(
            Label.PMIMP_Error_Workflow_Mapping_Target,
            new List<Object>{ key, target }
          )
        )
        .withField('statusMapping');
    } else {
      newKeyByOldKey.put(key, target);
      affectedItems += itemCount;
    }
  }
}
