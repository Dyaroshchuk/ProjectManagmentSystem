import { createElement } from "lwc";
import PmimpCard from "c/pmimpCard";
import { getNavigateCalledWith } from "lightning/navigation";

const ITEM = {
  id: "a03000000000001AAA",
  key: "PRJ-7",
  title: "Write the release notes",
  priority: "High",
  assigneeName: "Ada Lovelace",
  dueAt: "2027-01-15T10:00:00.000Z",
  isSubtask: false
};

function render(item) {
  const element = createElement("c-pmimp-card", { is: PmimpCard });
  element.item = item;
  document.body.appendChild(element);
  return element;
}

describe("c-pmimp-card", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("shows key, title, priority, assignee and due date", () => {
    const element = render(ITEM);
    const root = element.shadowRoot;
    expect(root.querySelector(".key").textContent).toBe("PRJ-7");
    expect(root.querySelector(".title").textContent).toBe(
      "Write the release notes"
    );
    expect(root.querySelector(".priority lightning-badge").label).toBe("High");
    expect(root.querySelector(".priority").className).toContain(
      "priority_high"
    );
    expect(root.querySelector(".assignee").textContent).toBe("Ada Lovelace");
    expect(root.querySelector("lightning-formatted-date-time").value).toBe(
      ITEM.dueAt
    );
    expect(root.querySelector(".subtask")).toBeNull();
  });

  it("shows the Subtask badge with the parent", () => {
    const element = render({
      ...ITEM,
      isSubtask: true,
      parentKey: "PRJ-1",
      parentTitle: "Release 1.0"
    });
    const subtask = element.shadowRoot.querySelector(".subtask");
    expect(subtask.querySelector("lightning-badge").label).toBe(
      "c.PMIMP_Card_Subtask"
    );
    expect(subtask.querySelector(".parent").textContent).toContain(
      "PRJ-1 Release 1.0"
    );
  });

  it("says Unassigned and hides empty parts", () => {
    const element = render({
      ...ITEM,
      assigneeName: null,
      priority: null,
      dueAt: null
    });
    const root = element.shadowRoot;
    expect(root.querySelector(".assignee").textContent).toBe(
      "c.PMIMP_Card_Unassigned"
    );
    expect(root.querySelector(".priority")).toBeNull();
    expect(root.querySelector(".due")).toBeNull();
  });

  it("opens the item when the key is clicked", () => {
    const element = render(ITEM);
    element.shadowRoot.querySelector(".key").click();
    const { pageReference } = getNavigateCalledWith();
    expect(pageReference.type).toBe("standard__recordPage");
    expect(pageReference.attributes.recordId).toBe(ITEM.id);
    expect(pageReference.attributes.actionName).toBe("view");
  });

  it("is draggable and hands over its ID", () => {
    const element = render(ITEM);
    const card = element.shadowRoot.querySelector("article");
    expect(card.getAttribute("draggable")).toBe("true");
    const data = {};
    const event = new CustomEvent("dragstart");
    event.dataTransfer = {
      setData: (type, value) => {
        data[type] = value;
      }
    };
    card.dispatchEvent(event);
    expect(data["text/plain"]).toBe(ITEM.id);
    expect(event.dataTransfer.effectAllowed).toBe("move");
  });

  it("is not draggable on a read-only board", () => {
    const element = createElement("c-pmimp-card", { is: PmimpCard });
    element.item = ITEM;
    element.readOnly = true;
    document.body.appendChild(element);
    expect(
      element.shadowRoot.querySelector("article").getAttribute("draggable")
    ).toBe("false");
  });

  // ---- "Move to..." (task 3.5) ----------------------------------------------------

  const STATUSES = [
    { statusKey: "TODO", label: "To Do" },
    { statusKey: "DONE", label: "Done" }
  ];

  function renderWithMenu(readOnly = false) {
    const element = createElement("c-pmimp-card", { is: PmimpCard });
    element.item = { ...ITEM, statusKey: "TODO" };
    element.statuses = STATUSES;
    element.readOnly = readOnly;
    document.body.appendChild(element);
    return element;
  }

  it("offers up, down and every other column", () => {
    const items = [
      ...renderWithMenu().shadowRoot.querySelectorAll("lightning-menu-item")
    ].map((item) => item.value);
    expect(items).toEqual(["up", "down", "status:DONE"]);
  });

  it("reports the chosen move", () => {
    const element = renderWithMenu();
    const handler = jest.fn();
    element.addEventListener("cardaction", handler);
    const menu = element.shadowRoot.querySelector("lightning-button-menu");
    menu.dispatchEvent(
      new CustomEvent("select", { detail: { value: "status:DONE" } })
    );
    menu.dispatchEvent(new CustomEvent("select", { detail: { value: "up" } }));
    expect(handler.mock.calls.map((call) => call[0].detail)).toEqual([
      { itemId: ITEM.id, action: "status", statusKey: "DONE" },
      { itemId: ITEM.id, action: "up" }
    ]);
  });

  it("has no menu on a read-only board", () => {
    expect(
      renderWithMenu(true).shadowRoot.querySelector("lightning-button-menu")
    ).toBeNull();
  });

  it("asks to open the item when the title is clicked", () => {
    const element = render(ITEM);
    const handler = jest.fn();
    element.addEventListener("cardopen", handler);
    element.shadowRoot.querySelector("button.title").click();
    expect(handler.mock.calls[0][0].detail).toEqual({ itemId: ITEM.id });
  });
});
