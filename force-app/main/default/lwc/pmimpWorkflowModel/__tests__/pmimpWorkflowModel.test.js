import {
  toModel,
  toDefinition,
  removedKeys,
  addStatus,
  removeStatus,
  moveStatus,
  updateStatus,
  setTransition,
  matrix
} from "c/pmimpWorkflowModel";

const SIMPLE = {
  schemaVersion: 1,
  defaultStatus: "TODO",
  statuses: [
    { key: "DONE", label: "Done", category: "DONE", order: 3 },
    {
      key: "TODO",
      label: "To Do",
      category: "NOT_STARTED",
      order: 1,
      color: "#9AA5B1"
    },
    { key: "DOING", label: "Doing", category: "IN_PROGRESS", order: 2 }
  ],
  transitions: { TODO: ["DOING"], DOING: ["TODO", "DONE"], DONE: ["DOING"] }
};

const keys = (model) => model.statuses.map((status) => status.key);
const uidOf = (model, key) =>
  model.statuses.find((status) => status.key === key).uid;

describe("c-pmimp-workflow-model", () => {
  it("round-trips a definition in column order", () => {
    const model = toModel(SIMPLE);
    expect(keys(model)).toEqual(["TODO", "DOING", "DONE"]);
    expect(model.restricted).toBe(true);
    expect(toDefinition(model)).toEqual({
      schemaVersion: 1,
      defaultStatus: "TODO",
      statuses: [
        {
          key: "TODO",
          label: "To Do",
          category: "NOT_STARTED",
          order: 1,
          color: "#9AA5B1"
        },
        { key: "DOING", label: "Doing", category: "IN_PROGRESS", order: 2 },
        { key: "DONE", label: "Done", category: "DONE", order: 3 }
      ],
      transitions: { TODO: ["DOING"], DOING: ["TODO", "DONE"], DONE: ["DOING"] }
    });
  });

  it("leaves transitions out when moves are not restricted", () => {
    const model = { ...toModel(SIMPLE), restricted: false };
    expect(toDefinition(model).transitions).toBeUndefined();
    const free = toModel({ ...SIMPLE, transitions: undefined });
    expect(free.restricted).toBe(false);
  });

  it("adds, moves and removes statuses", () => {
    let model = addStatus(toModel(SIMPLE));
    expect(keys(model)).toEqual(["TODO", "DOING", "DONE", "STATUS_4"]);
    expect(model.statuses[3]).toEqual(
      expect.objectContaining({ category: "NOT_STARTED", isNew: true })
    );
    model = moveStatus(model, uidOf(model, "STATUS_4"), -1);
    expect(keys(model)).toEqual(["TODO", "DOING", "STATUS_4", "DONE"]);
    expect(moveStatus(model, uidOf(model, "TODO"), -1)).toBe(model);

    model = removeStatus(model, uidOf(model, "DOING"));
    expect(keys(model)).toEqual(["TODO", "STATUS_4", "DONE"]);
    expect(model.transitions).toEqual({ TODO: [], DONE: [] });
    expect(removedKeys(SIMPLE, model)).toEqual(["DOING"]);
  });

  it("renames a key everywhere it is used", () => {
    let model = addStatus(toModel(SIMPLE));
    model = setTransition(model, "TODO", "STATUS_4", true);
    model = { ...model, defaultStatus: "STATUS_4" };
    model = updateStatus(model, uidOf(model, "STATUS_4"), "key", "BACKLOG");
    expect(model.transitions.TODO).toEqual(["DOING", "BACKLOG"]);
    expect(model.defaultStatus).toBe("BACKLOG");
    model = updateStatus(model, uidOf(model, "BACKLOG"), "label", "Backlog");
    expect(model.statuses[3].label).toBe("Backlog");
  });

  it("allows and forbids single moves", () => {
    let model = setTransition(toModel(SIMPLE), "TODO", "DONE", true);
    expect(model.transitions.TODO).toEqual(["DOING", "DONE"]);
    model = setTransition(model, "TODO", "DOING", false);
    expect(model.transitions.TODO).toEqual(["DONE"]);
  });

  it("builds the transition matrix with the diagonal locked", () => {
    const rows = matrix(toModel(SIMPLE));
    expect(rows.map((row) => row.from)).toEqual(["TODO", "DOING", "DONE"]);
    const todo = rows[0].cells;
    expect(todo.map((cell) => [cell.to, cell.checked, cell.disabled])).toEqual([
      ["TODO", true, true],
      ["DOING", true, false],
      ["DONE", false, false]
    ]);
  });

  it("drops moves to unknown or same statuses when saving", () => {
    const model = {
      ...toModel(SIMPLE),
      transitions: { TODO: ["TODO", "GONE", "DONE"] }
    };
    expect(toDefinition(model).transitions).toEqual({
      TODO: ["DONE"],
      DOING: [],
      DONE: []
    });
  });
});
