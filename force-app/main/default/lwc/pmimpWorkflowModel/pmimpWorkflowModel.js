/**
 * Pure helpers of the workflow editor (no DOM, no Apex): turn a workflow definition into
 * editable rows and back, and change those rows. Every function returns a new model.
 *
 * Model: { defaultStatus, restricted, transitions: { fromKey: [toKey] }, statuses: [
 *   { uid, key, label, category, color, isNew } ] } — statuses in column order.
 */

export const CATEGORIES = ["NOT_STARTED", "IN_PROGRESS", "DONE"];

let uidCounter = 0;
function nextUid() {
  uidCounter += 1;
  return `status-${uidCounter}`;
}

/**
 * Editable model of a definition.
 * @param {object} definition WorkflowDefinition (statuses, defaultStatus, transitions)
 * @returns {object} model
 */
export function toModel(definition) {
  const statuses = [...(definition.statuses || [])]
    .sort((a, b) => (a.order ?? Infinity) - (b.order ?? Infinity))
    .map((status) => ({
      uid: nextUid(),
      key: status.key,
      label: status.label || "",
      category: status.category,
      color: status.color || "",
      isNew: false
    }));
  const transitions = {};
  Object.entries(definition.transitions || {}).forEach(([from, targets]) => {
    transitions[from] = [...(targets || [])];
  });
  return {
    defaultStatus: definition.defaultStatus,
    restricted: Boolean(definition.transitions),
    transitions,
    statuses
  };
}

/**
 * Workflow JSON of a model (schemaVersion 1, order = row order).
 * @param {object} model editor model
 * @returns {object} definition
 */
export function toDefinition(model) {
  const keys = new Set(model.statuses.map((status) => status.key));
  const definition = {
    schemaVersion: 1,
    defaultStatus: model.defaultStatus,
    statuses: model.statuses.map((status, index) => {
      const row = {
        key: status.key,
        label: status.label,
        category: status.category,
        order: index + 1
      };
      if (status.color) {
        row.color = status.color;
      }
      return row;
    })
  };
  if (model.restricted) {
    definition.transitions = {};
    model.statuses.forEach(({ key }) => {
      definition.transitions[key] = (model.transitions[key] || []).filter(
        (to) => to !== key && keys.has(to)
      );
    });
  }
  return definition;
}

/**
 * Keys of the original workflow that the model no longer has.
 * @param {object} definition the saved definition
 * @param {object} model editor model
 * @returns {string[]} removed keys
 */
export function removedKeys(definition, model) {
  const kept = new Set(model.statuses.map((status) => status.key));
  return (definition.statuses || [])
    .map((status) => status.key)
    .filter((key) => !kept.has(key));
}

/**
 * Adds an empty NOT_STARTED status at the end.
 * @param {object} model editor model
 * @returns {object} model
 */
export function addStatus(model) {
  const taken = new Set(model.statuses.map((status) => status.key));
  let number = model.statuses.length + 1;
  while (taken.has(`STATUS_${number}`)) {
    number += 1;
  }
  return {
    ...model,
    statuses: [
      ...model.statuses,
      {
        uid: nextUid(),
        key: `STATUS_${number}`,
        label: "",
        category: "NOT_STARTED",
        color: "",
        isNew: true
      }
    ]
  };
}

/**
 * Removes a status and the moves to and from it.
 * @param {object} model editor model
 * @param {string} uid row
 * @returns {object} model
 */
export function removeStatus(model, uid) {
  const removed = model.statuses.find((status) => status.uid === uid);
  if (!removed) {
    return model;
  }
  const transitions = {};
  Object.entries(model.transitions).forEach(([from, targets]) => {
    if (from !== removed.key) {
      transitions[from] = targets.filter((to) => to !== removed.key);
    }
  });
  return {
    ...model,
    transitions,
    statuses: model.statuses.filter((status) => status.uid !== uid)
  };
}

/**
 * Moves a status up (-1) or down (+1).
 * @param {object} model editor model
 * @param {string} uid row
 * @param {number} delta -1 or +1
 * @returns {object} model
 */
export function moveStatus(model, uid, delta) {
  const from = model.statuses.findIndex((status) => status.uid === uid);
  const to = from + delta;
  if (from < 0 || to < 0 || to >= model.statuses.length) {
    return model;
  }
  const statuses = [...model.statuses];
  const [row] = statuses.splice(from, 1);
  statuses.splice(to, 0, row);
  return { ...model, statuses };
}

/**
 * Changes one field of a status. Renaming a key renames it in the transitions and the
 * default status too.
 * @param {object} model editor model
 * @param {string} uid row
 * @param {string} field key, label, category or color
 * @param {string} value new value
 * @returns {object} model
 */
export function updateStatus(model, uid, field, value) {
  const row = model.statuses.find((status) => status.uid === uid);
  if (!row) {
    return model;
  }
  const statuses = model.statuses.map((status) => {
    return status.uid === uid ? { ...status, [field]: value } : status;
  });
  if (field !== "key") {
    return { ...model, statuses };
  }
  const rename = (key) => (key === row.key ? value : key);
  const transitions = {};
  Object.entries(model.transitions).forEach(([from, targets]) => {
    transitions[rename(from)] = targets.map(rename);
  });
  return {
    ...model,
    statuses,
    transitions,
    defaultStatus: rename(model.defaultStatus)
  };
}

/**
 * Allows or forbids one move.
 * @param {object} model editor model
 * @param {string} from source key
 * @param {string} to target key
 * @param {boolean} allowed whether the move is allowed
 * @returns {object} model
 */
export function setTransition(model, from, to, allowed) {
  const targets = (model.transitions[from] || []).filter(
    (target) => target !== to
  );
  if (allowed) {
    targets.push(to);
  }
  return {
    ...model,
    transitions: { ...model.transitions, [from]: targets }
  };
}

/**
 * Rows of the transition matrix: one per source status, one cell per target.
 * @param {object} model editor model
 * @returns {Array} [{ from, label, cells: [{ id, from, to, checked, disabled }] }]
 */
export function matrix(model) {
  return model.statuses.map((from) => ({
    from: from.key,
    label: from.label || from.key,
    cells: model.statuses.map((to) => ({
      id: `${from.uid}-${to.uid}`,
      from: from.key,
      to: to.key,
      checked:
        from.key === to.key ||
        (model.transitions[from.key] || []).includes(to.key),
      disabled: from.key === to.key
    }))
  }));
}
