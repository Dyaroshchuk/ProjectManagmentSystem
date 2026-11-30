/**
 * Pure board-state helpers for moving cards (no DOM, no Apex): plan a drop, apply it
 * optimistically, and merge the server's answer.
 */

/**
 * Plans dropping a card at an index of a column.
 * @param {Array} columns board columns (BoardColumnDto-like, items in board order)
 * @param {string} itemId card being moved
 * @param {string} statusKey target column
 * @param {number} index drop index in the target column as it is shown (moved card included)
 * @returns {object|null} { item, fromStatusKey, statusKey, afterId, beforeId, columns } or
 * null when nothing would change (unknown card or column, same place)
 */
export function planMove(columns, itemId, statusKey, index) {
  const from = columns.find((column) =>
    column.items.some((item) => item.id === itemId)
  );
  const to = columns.find((column) => column.statusKey === statusKey);
  if (!from || !to) {
    return null;
  }
  const fromIndex = from.items.findIndex((item) => item.id === itemId);
  const item = from.items[fromIndex];
  const sameColumn = from === to;
  const targetItems = to.items.filter((candidate) => candidate.id !== itemId);
  let position = sameColumn && fromIndex < index ? index - 1 : index;
  position = Math.max(0, Math.min(position, targetItems.length));
  if (sameColumn && position === fromIndex) {
    return null;
  }
  const moved = { ...item, statusKey };
  const newTarget = [...targetItems];
  newTarget.splice(position, 0, moved);
  return {
    item,
    fromStatusKey: from.statusKey,
    statusKey,
    afterId: newTarget[position - 1]?.id ?? null,
    beforeId: newTarget[position + 1]?.id ?? null,
    columns: columns.map((column) => {
      if (column === to) {
        return {
          ...column,
          items: newTarget,
          totalCount: sameColumn ? column.totalCount : column.totalCount + 1
        };
      }
      if (column === from) {
        return {
          ...column,
          items: column.items.filter((candidate) => candidate.id !== itemId),
          totalCount: column.totalCount - 1
        };
      }
      return column;
    })
  };
}

/**
 * Replaces a card with the server's version (new position, lastModifiedAt...).
 * @param {Array} columns board columns
 * @param {object} saved WorkItemDto returned by the server
 * @returns {Array} new columns
 */
export function replaceItem(columns, saved) {
  return columns.map((column) => {
    if (!column.items.some((item) => item.id === saved.id)) {
      return column;
    }
    return {
      ...column,
      items: column.items.map((item) => (item.id === saved.id ? saved : item))
    };
  });
}

/**
 * Replaces one column's items with a freshly loaded first page.
 * @param {Array} columns board columns
 * @param {string} statusKey column to replace
 * @param {object} page BoardPageDto
 * @returns {Array} new columns
 */
export function replaceColumnItems(columns, statusKey, page) {
  return columns.map((column) => {
    if (column.statusKey !== statusKey) {
      return column;
    }
    return {
      ...column,
      items: page.items,
      hasMore: page.hasMore,
      nextCursor: page.nextCursor
    };
  });
}
