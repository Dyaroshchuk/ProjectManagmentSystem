/**
 * @description Fractional board positions (Position__c, 6 decimals). A card dropped between
 * two neighbours gets their midpoint, at the top neighbour - 1, at the bottom neighbour + 1.
 * The neighbours must still be adjacent in the target column, else the client's view is
 * stale (CONFLICT). When a gap gets smaller than {@link #REBALANCE_GAP}, the column is
 * renumbered 1..n by {@link PositionRebalanceQueueable}; with no room left at all, it is
 * renumbered at once.
 */
public with sharing class PositionService {
  /** @description Below this gap the column is renumbered. */
  public static final Decimal REBALANCE_GAP = 0.00001;
  /** @description Distance between positions after a renumbering, and above/below an end. */
  public static final Decimal STEP = 1;
  private static final Integer SCALE = 6;

  /** @description Service instance; tests may replace it with a stub. */
  @TestVisible
  public static PositionService instance {
    get {
      if (instance == null) {
        instance = new PositionService();
      }
      return instance;
    }
    private set;
  }

  /** @description Where a card goes: its column and its neighbours there. */
  public class Slot {
    /** @description Project. */
    public Id projectId;
    /** @description Target column. */
    public String statusKey;
    /** @description The card being moved (excluded from the column). */
    public Id movingId;
    /** @description Neighbour above, or null for the top. */
    public Work_Item__c after;
    /** @description Neighbour below, or null for the bottom. */
    public Work_Item__c before;
  }

  /** @description The computed position. */
  public class Placement {
    /** @description New Position__c. */
    public Decimal position;
    /** @description Whether the column should be renumbered soon. */
    public Boolean needsRebalance = false;
  }

  /**
   * @description Position for a card in a slot.
   * @param slot column and neighbours (with Position__c)
   * @return position, and whether to rebalance
   * @throws ConflictException when the neighbours aren't adjacent any more
   */
  public Placement place(Slot slot) {
    requireAdjacent(slot);
    Placement placement = new Placement();
    if (slot.after != null && slot.before != null) {
      Decimal low = slot.after.Position__c;
      Decimal high = slot.before.Position__c;
      Decimal middle = ((low + high) / 2).setScale(SCALE);
      if (middle <= low || middle >= high) {
        Map<Id, Decimal> renumbered = rebalance(slot.projectId, slot.statusKey);
        low = renumbered.get(slot.after.Id);
        high = renumbered.get(slot.before.Id);
        middle = ((low + high) / 2).setScale(SCALE);
      }
      placement.position = middle;
      placement.needsRebalance = middle - low < REBALANCE_GAP;
    } else if (slot.after != null) {
      placement.position = slot.after.Position__c + STEP;
    } else if (slot.before != null) {
      placement.position = slot.before.Position__c - STEP;
    } else {
      placement.position = bottomOf(slot) + STEP;
    }
    return placement;
  }

  /**
   * @description Renumbers a column 1, 2, 3... in its current order (archived items
   * excluded). System maintenance: SYSTEM_MODE.
   * @param projectId project
   * @param statusKey column
   * @return new position by item ID
   */
  public Map<Id, Decimal> rebalance(Id projectId, String statusKey) {
    List<Work_Item__c> items = [
      SELECT Id
      FROM Work_Item__c
      WHERE
        Project__c = :projectId
        AND Status_Key__c = :statusKey
        AND Is_Archived__c = FALSE
      WITH SYSTEM_MODE
      ORDER BY Position__c ASC NULLS LAST, Id ASC
    ];
    Map<Id, Decimal> positions = new Map<Id, Decimal>();
    for (Integer i = 0; i < items.size(); i++) {
      items[i].Position__c = STEP * (i + 1);
      positions.put(items[i].Id, items[i].Position__c);
    }
    Database.update(items, System.AccessLevel.SYSTEM_MODE);
    return positions;
  }

  // Nothing else may sit between the neighbours (or beyond a single neighbour at an end).
  private static void requireAdjacent(Slot slot) {
    Decimal low = slot.after?.Position__c;
    Decimal high = slot.before?.Position__c;
    if (low == null && high == null) {
      return;
    }
    if (low != null && high != null && low >= high) {
      throw stale();
    }
    if (countBetween(slot, low, high) > 0) {
      throw stale();
    }
  }

  // Other active items of the column above low and/or below high.
  private static Integer countBetween(Slot slot, Decimal low, Decimal high) {
    Id projectId = slot.projectId;
    String statusKey = slot.statusKey;
    Id movingId = slot.movingId;
    if (high == null) {
      return [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE
          Project__c = :projectId
          AND Status_Key__c = :statusKey
          AND Is_Archived__c = FALSE
          AND Id != :movingId
          AND Position__c > :low
        WITH USER_MODE
      ];
    }
    if (low == null) {
      return [
        SELECT COUNT()
        FROM Work_Item__c
        WHERE
          Project__c = :projectId
          AND Status_Key__c = :statusKey
          AND Is_Archived__c = FALSE
          AND Id != :movingId
          AND Position__c < :high
        WITH USER_MODE
      ];
    }
    return [
      SELECT COUNT()
      FROM Work_Item__c
      WHERE
        Project__c = :projectId
        AND Status_Key__c = :statusKey
        AND Is_Archived__c = FALSE
        AND Id != :movingId
        AND Position__c > :low
        AND Position__c < :high
      WITH USER_MODE
    ];
  }

  private static Decimal bottomOf(Slot slot) {
    AggregateResult row = [
      SELECT MAX(Position__c) bottom
      FROM Work_Item__c
      WHERE
        Project__c = :slot.projectId
        AND Status_Key__c = :slot.statusKey
        AND Is_Archived__c = FALSE
        AND Id != :slot.movingId
      WITH USER_MODE
    ];
    Decimal bottom = (Decimal) row.get('bottom');
    return bottom == null ? 0 : bottom;
  }

  private static ConflictException stale() {
    return (ConflictException) new ConflictException(
        Label.PMIMP_Error_Board_Stale
      )
      .withField('position');
  }
}
