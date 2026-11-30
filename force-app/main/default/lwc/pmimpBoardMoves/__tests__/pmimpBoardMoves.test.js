import { planMove, replaceItem, replaceColumnItems } from "c/pmimpBoardMoves";

function board() {
  return [
    {
      statusKey: "TODO",
      totalCount: 3,
      items: [
        { id: "a", statusKey: "TODO" },
        { id: "b", statusKey: "TODO" },
        { id: "c", statusKey: "TODO" }
      ]
    },
    {
      statusKey: "DOING",
      totalCount: 2,
      items: [
        { id: "d", statusKey: "DOING" },
        { id: "e", statusKey: "DOING" }
      ]
    },
    { statusKey: "DONE", totalCount: 0, items: [] }
  ];
}

const ids = (column) => column.items.map((item) => item.id);

describe("c-pmimp-board-moves planMove", () => {
  it("moves down inside a column (the dragged card counts in the index)", () => {
    // drop "a" between "b" and "c": shown index 2
    const plan = planMove(board(), "a", "TODO", 2);
    expect(ids(plan.columns[0])).toEqual(["b", "a", "c"]);
    expect(plan.afterId).toBe("b");
    expect(plan.beforeId).toBe("c");
    expect(plan.columns[0].totalCount).toBe(3);
  });

  it("moves up inside a column", () => {
    const plan = planMove(board(), "c", "TODO", 0);
    expect(ids(plan.columns[0])).toEqual(["c", "a", "b"]);
    expect(plan.afterId).toBeNull();
    expect(plan.beforeId).toBe("a");
  });

  it("moves to another column and keeps the counts right", () => {
    const plan = planMove(board(), "b", "DOING", 1);
    expect(ids(plan.columns[0])).toEqual(["a", "c"]);
    expect(ids(plan.columns[1])).toEqual(["d", "b", "e"]);
    expect(plan.columns[1].items[1].statusKey).toBe("DOING");
    expect(plan.afterId).toBe("d");
    expect(plan.beforeId).toBe("e");
    expect(plan.fromStatusKey).toBe("TODO");
    expect(plan.columns[0].totalCount).toBe(2);
    expect(plan.columns[1].totalCount).toBe(3);
  });

  it("drops at the end or into an empty column", () => {
    let plan = planMove(board(), "a", "DOING", 99);
    expect(ids(plan.columns[1])).toEqual(["d", "e", "a"]);
    expect(plan.afterId).toBe("e");
    expect(plan.beforeId).toBeNull();

    plan = planMove(board(), "a", "DONE", 0);
    expect(ids(plan.columns[2])).toEqual(["a"]);
    expect(plan.afterId).toBeNull();
    expect(plan.beforeId).toBeNull();
  });

  it("does nothing for the same place or unknown cards and columns", () => {
    expect(planMove(board(), "b", "TODO", 1)).toBeNull();
    expect(planMove(board(), "b", "TODO", 2)).toBeNull(); // just below itself
    expect(planMove(board(), "zzz", "TODO", 0)).toBeNull();
    expect(planMove(board(), "a", "NOPE", 0)).toBeNull();
  });

  it("leaves the original board untouched", () => {
    const original = board();
    planMove(original, "a", "DOING", 0);
    expect(ids(original[0])).toEqual(["a", "b", "c"]);
    expect(ids(original[1])).toEqual(["d", "e"]);
  });
});

describe("c-pmimp-board-moves replaceItem / replaceColumnItems", () => {
  it("swaps in the server's version of a card", () => {
    const saved = { id: "d", statusKey: "DOING", position: 1.5 };
    const columns = replaceItem(board(), saved);
    expect(columns[1].items[0]).toBe(saved);
    expect(columns[0]).toEqual(board()[0]);
  });

  it("replaces one column's items with a fresh page", () => {
    const columns = replaceColumnItems(board(), "DOING", {
      items: [{ id: "x" }],
      hasMore: true,
      nextCursor: "c2"
    });
    expect(ids(columns[1])).toEqual(["x"]);
    expect(columns[1].hasMore).toBe(true);
    expect(columns[1].nextCursor).toBe("c2");
    expect(ids(columns[0])).toEqual(["a", "b", "c"]);
  });
});
