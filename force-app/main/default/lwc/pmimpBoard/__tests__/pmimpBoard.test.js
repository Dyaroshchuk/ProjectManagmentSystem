import { createElement } from "lwc";
import PmimpBoard from "c/pmimpBoard";
import getBoard from "@salesforce/apex/BoardController.getBoard";
import loadMore from "@salesforce/apex/BoardController.loadMore";

jest.mock(
  "@salesforce/apex/BoardController.getBoard",
  () => {
    const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
    return { default: createApexTestWireAdapter(jest.fn()) };
  },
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
        { id: "i1", key: "WEB-1", title: "One" },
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
});
