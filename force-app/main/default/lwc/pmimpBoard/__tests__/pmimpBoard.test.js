import { createElement } from "lwc";
import PmimpBoard from "c/pmimpBoard";
import getBoard from "@salesforce/apex/BoardController.getBoard";
import loadMore from "@salesforce/apex/BoardController.loadMore";
import moveItem from "@salesforce/apex/WorkItemController.moveItem";
import LightningConfirm from "lightning/confirm";
import PmimpItemModal from "c/pmimpItemModal";
import { refreshApex } from "@salesforce/apex";

jest.mock(
  "@salesforce/apex",
  () => ({ refreshApex: jest.fn(() => Promise.resolve()) }),
  { virtual: true }
);

jest.mock(
  "@salesforce/apex/BoardController.getBoard",
  () => {
    const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
    return { default: createApexTestWireAdapter(jest.fn()) };
  },
  { virtual: true }
);

jest.mock(
  "@salesforce/apex/WorkItemController.moveItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

jest.mock(
  "@salesforce/apex/BoardController.loadMore",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

// Event name of ShowToastEvent (the stub does not export it).
const TOAST_EVENT = "lightning__showtoast";

const BOARD = {
  projectId: "a02000000000001AAA",
  projectName: "Website",
  readOnly: false,
  workflowVersion: 1,
  columns: [
    {
      statusKey: "TODO",
      label: "To Do",
      totalCount: 3,
      hasMore: true,
      nextCursor: "c1",
      items: [
        {
          id: "i1",
          key: "WEB-1",
          title: "One",
          lastModifiedAt: "2026-11-30T10:00:00.000Z"
        },
        { id: "i2", key: "WEB-2", title: "Two" }
      ]
    },
    {
      statusKey: "DONE",
      label: "Done",
      totalCount: 0,
      hasMore: false,
      items: []
    }
  ]
};

function render() {
  const element = createElement("c-pmimp-board", { is: PmimpBoard });
  element.recordId = BOARD.projectId;
  document.body.appendChild(element);
  return element;
}

// Lets pending promises (Apex calls, re-renders) settle.
function flush() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

describe("c-pmimp-board", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("shows a spinner until the board arrives", () => {
    const element = render();
    expect(
      element.shadowRoot.querySelector("lightning-spinner")
    ).not.toBeNull();
    expect(element.shadowRoot.querySelector(".board")).toBeNull();
  });

  it("renders one column per workflow status", async () => {
    const element = render();
    getBoard.emit(BOARD);
    await flush();
    const columns = element.shadowRoot.querySelectorAll("c-pmimp-board-column");
    expect(columns.length).toBe(2);
    expect(columns[0].column.label).toBe("To Do");
    expect(columns[0].column.items.length).toBe(2);
    expect(element.shadowRoot.querySelector("lightning-spinner")).toBeNull();
    expect(element.shadowRoot.querySelector(".read-only")).toBeNull();
  });

  it("asks for the project's board", async () => {
    render();
    await flush();
    expect(getBoard.getLastConfig()).toEqual({
      projectId: BOARD.projectId,
      filters: null,
      pageSize: 50
    });
  });

  it("shows the read-only banner for an archived project", async () => {
    const element = render();
    getBoard.emit({ ...BOARD, readOnly: true });
    await flush();
    expect(
      element.shadowRoot.querySelector(".read-only").textContent.trim()
    ).toBe("c.PMIMP_Board_Read_Only");
    expect(
      element.shadowRoot.querySelector("c-pmimp-board-column").readOnly
    ).toBe(true);
  });

  it("shows the server's message when the board can't load", async () => {
    const element = render();
    getBoard.error({
      message: JSON.stringify({
        code: "NOT_FOUND",
        message: "The project does not exist or you do not have access to it."
      })
    });
    await flush();
    expect(element.shadowRoot.querySelector(".message").textContent).toBe(
      "The project does not exist or you do not have access to it."
    );
    expect(element.shadowRoot.querySelector(".board")).toBeNull();
    expect(element.shadowRoot.querySelector(".retry")).not.toBeNull();
  });

  it("appends the next page of a column", async () => {
    loadMore.mockResolvedValue({
      items: [{ id: "i3", key: "WEB-3", title: "Three" }],
      hasMore: false,
      nextCursor: null
    });
    const element = render();
    getBoard.emit(BOARD);
    await flush();
    const todo = element.shadowRoot.querySelector("c-pmimp-board-column");
    todo.dispatchEvent(
      new CustomEvent("loadmore", {
        detail: { statusKey: "TODO", cursor: "c1" }
      })
    );
    await flush();
    expect(loadMore).toHaveBeenCalledWith({
      request: {
        projectId: BOARD.projectId,
        statusKey: "TODO",
        filters: null,
        cursor: "c1",
        pageSize: 50
      }
    });
    const column = element.shadowRoot.querySelector(
      "c-pmimp-board-column"
    ).column;
    expect(column.items.map((item) => item.key)).toEqual([
      "WEB-1",
      "WEB-2",
      "WEB-3"
    ]);
    expect(column.hasMore).toBe(false);
  });

  it("shows a toast when the next page fails", async () => {
    loadMore.mockRejectedValue({
      body: {
        message: JSON.stringify({ code: "VALIDATION", message: "Bad cursor" })
      }
    });
    const element = render();
    const toast = jest.fn();
    element.addEventListener(TOAST_EVENT, toast);
    getBoard.emit(BOARD);
    await flush();
    element.shadowRoot.querySelector("c-pmimp-board-column").dispatchEvent(
      new CustomEvent("loadmore", {
        detail: { statusKey: "TODO", cursor: "c1" }
      })
    );
    await flush();
    expect(toast).toHaveBeenCalledTimes(1);
    expect(toast.mock.calls[0][0].detail.message).toBe("Bad cursor");
    expect(toast.mock.calls[0][0].detail.variant).toBe("error");
  });

  // ---- drag and drop (task 3.4) ----------------------------------------------------

  async function renderBoard() {
    const element = render();
    getBoard.emit(BOARD);
    await flush();
    return element;
  }

  function columnsOf(element) {
    return [...element.shadowRoot.querySelectorAll("c-pmimp-board-column")].map(
      (column) => column.column
    );
  }

  async function drop(element, itemId, statusKey, index) {
    const target = [
      ...element.shadowRoot.querySelectorAll("c-pmimp-board-column")
    ].find((column) => column.column.statusKey === statusKey);
    target.dispatchEvent(
      new CustomEvent("cardmove", { detail: { itemId, statusKey, index } })
    );
    await flush();
  }

  function apexError(code, message) {
    return { body: { message: JSON.stringify({ code, message }) } };
  }

  it("moves a dropped card and keeps the server's version", async () => {
    moveItem.mockResolvedValue({
      id: "i1",
      key: "WEB-1",
      title: "One",
      statusKey: "DONE",
      position: 1
    });
    const element = await renderBoard();
    await drop(element, "i1", "DONE", 0);

    expect(moveItem).toHaveBeenCalledWith({
      request: {
        itemId: "i1",
        statusKey: "DONE",
        afterItemId: null,
        beforeItemId: null,
        lastModifiedAt: "2026-11-30T10:00:00.000Z",
        confirmParentReopen: false
      }
    });
    const [todo, done] = columnsOf(element);
    expect(todo.items.map((item) => item.id)).toEqual(["i2"]);
    expect(done.items).toEqual([
      expect.objectContaining({ id: "i1", position: 1 })
    ]);
    expect(done.totalCount).toBe(1);
  });

  it("puts the card back and says why when the move fails", async () => {
    moveItem.mockRejectedValue(
      apexError("INVALID_TRANSITION", "The workflow does not allow it.")
    );
    const element = await renderBoard();
    const toast = jest.fn();
    element.addEventListener(TOAST_EVENT, toast);
    await drop(element, "i1", "DONE", 0);

    const [todo, done] = columnsOf(element);
    expect(todo.items.map((item) => item.id)).toEqual(["i1", "i2"]);
    expect(done.items).toEqual([]);
    expect(toast.mock.calls[0][0].detail).toEqual(
      expect.objectContaining({
        title: "c.PMIMP_Board_Move_Failed",
        message: "The workflow does not allow it.",
        variant: "error"
      })
    );
    expect(loadMore).not.toHaveBeenCalled();
  });

  it("reloads both columns after a conflict", async () => {
    moveItem.mockRejectedValue(apexError("CONFLICT", "Reload the column."));
    loadMore.mockImplementation(({ request }) =>
      Promise.resolve({
        items: [{ id: `fresh-${request.statusKey}` }],
        hasMore: false,
        nextCursor: null
      })
    );
    const element = await renderBoard();
    await drop(element, "i1", "DONE", 0);

    const reloaded = loadMore.mock.calls.map((call) => call[0].request);
    expect(reloaded).toEqual([
      expect.objectContaining({
        statusKey: "TODO",
        cursor: null,
        pageSize: 50
      }),
      expect.objectContaining({ statusKey: "DONE", cursor: null, pageSize: 50 })
    ]);
    const [todo, done] = columnsOf(element);
    expect(todo.items.map((item) => item.id)).toEqual(["fresh-TODO"]);
    expect(done.items.map((item) => item.id)).toEqual(["fresh-DONE"]);
  });

  it("asks before reopening a parent and retries with the confirmation", async () => {
    moveItem
      .mockRejectedValueOnce(
        apexError("CONFIRMATION_REQUIRED", "This reopens WEB-9.")
      )
      .mockResolvedValueOnce({ id: "i1", statusKey: "DONE", position: 1 });
    const confirm = jest
      .spyOn(LightningConfirm, "open")
      .mockResolvedValue(true);
    const element = await renderBoard();
    await drop(element, "i1", "DONE", 0);

    expect(confirm).toHaveBeenCalledWith(
      expect.objectContaining({
        label: "c.PMIMP_Board_Reopen_Title",
        message: "This reopens WEB-9."
      })
    );
    expect(moveItem).toHaveBeenCalledTimes(2);
    expect(moveItem.mock.calls[1][0].request.confirmParentReopen).toBe(true);
    expect(columnsOf(element)[1].items.map((item) => item.id)).toEqual(["i1"]);
    confirm.mockRestore();
  });

  it("puts the card back when reopening is declined", async () => {
    moveItem.mockRejectedValue(
      apexError("CONFIRMATION_REQUIRED", "This reopens WEB-9.")
    );
    const confirm = jest
      .spyOn(LightningConfirm, "open")
      .mockResolvedValue(false);
    const element = await renderBoard();
    await drop(element, "i1", "DONE", 0);

    expect(moveItem).toHaveBeenCalledTimes(1);
    expect(columnsOf(element)[0].items.map((item) => item.id)).toEqual([
      "i1",
      "i2"
    ]);
    confirm.mockRestore();
  });

  it("does nothing when a card is dropped where it was", async () => {
    const element = await renderBoard();
    await drop(element, "i1", "TODO", 0);
    expect(moveItem).not.toHaveBeenCalled();
  });

  // ---- filters and "Move to..." (task 3.5) ----------------------------------------------

  it("offers the assignees of the unfiltered board", async () => {
    const element = render();
    getBoard.emit({
      ...BOARD,
      columns: [
        {
          ...BOARD.columns[0],
          items: [
            { id: "i1", assigneeId: "u2", assigneeName: "Zoe" },
            { id: "i2", assigneeId: "u1", assigneeName: "Ada" },
            { id: "i3", assigneeId: "u2", assigneeName: "Zoe" },
            { id: "i4" }
          ]
        }
      ]
    });
    await flush();
    expect(
      element.shadowRoot.querySelector("c-pmimp-board-filters").assignees
    ).toEqual([
      { value: "u1", label: "Ada" },
      { value: "u2", label: "Zoe" }
    ]);
  });

  it("reloads the board with the chosen filters and uses them for paging", async () => {
    const element = await renderBoard();
    const filters = element.shadowRoot.querySelector("c-pmimp-board-filters");
    filters.dispatchEvent(
      new CustomEvent("filterchange", {
        detail: { assigneeId: "u1", mineOnly: false }
      })
    );
    await flush();
    expect(getBoard.getLastConfig().filters).toEqual({
      assigneeId: "u1",
      mineOnly: false
    });

    getBoard.emit(BOARD);
    await flush();
    loadMore.mockResolvedValue({ items: [], hasMore: false, nextCursor: null });
    element.shadowRoot.querySelector("c-pmimp-board-column").dispatchEvent(
      new CustomEvent("loadmore", {
        detail: { statusKey: "TODO", cursor: "c1" }
      })
    );
    await flush();
    expect(loadMore.mock.calls[0][0].request.filters).toEqual({
      assigneeId: "u1",
      mineOnly: false
    });

    filters.dispatchEvent(
      new CustomEvent("filterchange", {
        detail: { assigneeId: null, mineOnly: false }
      })
    );
    await flush();
    expect(getBoard.getLastConfig().filters).toBeNull();
  });

  it("gives every column the list of columns for the Move to menu", async () => {
    const element = await renderBoard();
    expect(
      element.shadowRoot.querySelector("c-pmimp-board-column").statuses
    ).toEqual([
      { statusKey: "TODO", label: "To Do" },
      { statusKey: "DONE", label: "Done" }
    ]);
  });

  // ---- item modal (task 3.6) -------------------------------------------------------

  it("opens the item modal for a new item and reloads after a save", async () => {
    const open = jest
      .spyOn(PmimpItemModal, "open")
      .mockResolvedValue({ saved: { id: "new" } });
    const element = await renderBoard();
    element.shadowRoot.querySelector(".new-item").click();
    await flush();
    expect(open).toHaveBeenCalledWith({
      size: "small",
      projectId: BOARD.projectId,
      itemId: null,
      statuses: [
        { statusKey: "TODO", label: "To Do" },
        { statusKey: "DONE", label: "Done" }
      ],
      readOnly: false
    });
    expect(refreshApex).toHaveBeenCalled();
    open.mockRestore();
  });

  it("opens the item modal for a card and keeps the board when cancelled", async () => {
    const open = jest
      .spyOn(PmimpItemModal, "open")
      .mockResolvedValue(undefined);
    const element = await renderBoard();
    element.shadowRoot
      .querySelector("c-pmimp-board-column")
      .dispatchEvent(new CustomEvent("cardopen", { detail: { itemId: "i1" } }));
    await flush();
    expect(open.mock.calls[0][0].itemId).toBe("i1");
    expect(refreshApex).not.toHaveBeenCalled();
    open.mockRestore();
  });

  it("has no New item button on a read-only board", async () => {
    const element = render();
    getBoard.emit({ ...BOARD, readOnly: true });
    await flush();
    expect(element.shadowRoot.querySelector(".new-item")).toBeNull();
  });
});
