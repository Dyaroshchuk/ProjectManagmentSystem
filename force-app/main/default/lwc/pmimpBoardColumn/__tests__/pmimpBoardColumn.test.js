import { createElement } from "lwc";
import PmimpBoardColumn from "c/pmimpBoardColumn";

const COLUMN = {
  statusKey: "IN_PROGRESS",
  label: "In Progress",
  category: "IN_PROGRESS",
  color: "#2F80ED",
  totalCount: 3,
  hasMore: true,
  nextCursor: "cursor-1",
  items: [
    { id: "a1", key: "PRJ-1", title: "One" },
    { id: "a2", key: "PRJ-2", title: "Two" }
  ]
};

function render(column) {
  const element = createElement("c-pmimp-board-column", {
    is: PmimpBoardColumn
  });
  element.column = column;
  document.body.appendChild(element);
  return element;
}

describe("c-pmimp-board-column", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("shows the header, the count and one card per item", () => {
    const root = render(COLUMN).shadowRoot;
    expect(root.querySelector(".label").textContent.trim()).toBe("In Progress");
    expect(root.querySelector(".count").textContent).toBe(
      "c.PMIMP_Board_Item_Count"
    );
    const cards = root.querySelectorAll("c-pmimp-card");
    expect(cards.length).toBe(2);
    expect(cards[1].item.key).toBe("PRJ-2");
    expect(root.querySelector(".empty")).toBeNull();
    expect(
      root.querySelector(".column-header").getAttribute("style")
    ).toContain("#2F80ED");
  });

  it("asks for the next page", () => {
    const element = render(COLUMN);
    const handler = jest.fn();
    element.addEventListener("loadmore", handler);
    element.shadowRoot.querySelector(".load-more").click();
    expect(handler).toHaveBeenCalledTimes(1);
    expect(handler.mock.calls[0][0].detail).toEqual({
      statusKey: "IN_PROGRESS",
      cursor: "cursor-1"
    });
  });

  it("shows the empty state and no Load more at the end", () => {
    const root = render({
      ...COLUMN,
      totalCount: 0,
      items: [],
      hasMore: false,
      nextCursor: null
    }).shadowRoot;
    expect(root.querySelector(".empty").textContent.trim()).toBe(
      "c.PMIMP_Board_Empty_Column"
    );
    expect(root.querySelector(".load-more")).toBeNull();
  });

  it("ignores a color that is not #RRGGBB", () => {
    const root = render({
      ...COLUMN,
      color: "red;background:url(x)"
    }).shadowRoot;
    expect(
      root.querySelector(".column-header").getAttribute("style")
    ).toBeFalsy();
  });

  // A drag event with the given card ID and pointer position.
  function dragEvent(type, itemId, clientY) {
    const event = new CustomEvent(type, { cancelable: true });
    event.dataTransfer = { getData: () => itemId };
    event.clientY = clientY;
    return event;
  }

  // Cards 40px high, stacked from y = 0.
  function layOutCards(root) {
    root.querySelectorAll("c-pmimp-card").forEach((card, i) => {
      card.getBoundingClientRect = () => ({ top: i * 40, height: 40 });
    });
  }

  it("reports where a card was dropped", () => {
    const element = render(COLUMN);
    const root = element.shadowRoot;
    layOutCards(root);
    const handler = jest.fn();
    element.addEventListener("cardmove", handler);
    const zone = root.querySelector(".items");

    const over = dragEvent("dragover", "x", 0);
    zone.dispatchEvent(over);
    expect(over.defaultPrevented).toBe(true);

    zone.dispatchEvent(dragEvent("drop", "x", 50)); // below the middle of card 0
    zone.dispatchEvent(dragEvent("drop", "x", 500)); // past the last card
    expect(handler.mock.calls.map((call) => call[0].detail)).toEqual([
      { itemId: "x", statusKey: "IN_PROGRESS", index: 1 },
      { itemId: "x", statusKey: "IN_PROGRESS", index: 2 }
    ]);
  });

  it("highlights while a card is over it", async () => {
    const element = render(COLUMN);
    const zone = element.shadowRoot.querySelector(".items");
    zone.dispatchEvent(dragEvent("dragover", "x", 0));
    await Promise.resolve();
    expect(zone.classList).toContain("drag-over");
    zone.dispatchEvent(new CustomEvent("dragleave"));
    await Promise.resolve();
    expect(zone.classList).not.toContain("drag-over");
  });

  it("ignores drops on a read-only board", () => {
    const element = createElement("c-pmimp-board-column", {
      is: PmimpBoardColumn
    });
    element.column = COLUMN;
    element.readOnly = true;
    document.body.appendChild(element);
    const handler = jest.fn();
    element.addEventListener("cardmove", handler);
    const zone = element.shadowRoot.querySelector(".items");
    const over = dragEvent("dragover", "x", 0);
    zone.dispatchEvent(over);
    zone.dispatchEvent(dragEvent("drop", "x", 0));
    expect(over.defaultPrevented).toBe(false);
    expect(handler).not.toHaveBeenCalled();
  });

  // ---- "Move to..." (task 3.5) ----------------------------------------------------

  function cardAction(element, detail) {
    const handler = jest.fn();
    element.addEventListener("cardmove", handler);
    element.shadowRoot
      .querySelectorAll("c-pmimp-card")[0]
      .dispatchEvent(new CustomEvent("cardaction", { detail }));
    return handler;
  }

  it("turns Move up / down into a move inside the column", () => {
    const element = render(COLUMN);
    const down = cardAction(element, { itemId: "a1", action: "down" });
    expect(down.mock.calls[0][0].detail).toEqual({
      itemId: "a1",
      statusKey: "IN_PROGRESS",
      index: 2
    });
    const upFromTop = cardAction(element, { itemId: "a1", action: "up" });
    expect(upFromTop).not.toHaveBeenCalled();
  });

  it("moves to the top of another column", () => {
    const element = render(COLUMN);
    const handler = cardAction(element, {
      itemId: "a1",
      action: "status",
      statusKey: "DONE"
    });
    expect(handler.mock.calls[0][0].detail).toEqual({
      itemId: "a1",
      statusKey: "DONE",
      index: 0
    });
  });

  it("passes the columns and read-only state to its cards", () => {
    const element = createElement("c-pmimp-board-column", {
      is: PmimpBoardColumn
    });
    element.column = COLUMN;
    element.readOnly = true;
    element.statuses = [{ statusKey: "DONE", label: "Done" }];
    document.body.appendChild(element);
    const card = element.shadowRoot.querySelector("c-pmimp-card");
    expect(card.readOnly).toBe(true);
    expect(card.statuses).toEqual([{ statusKey: "DONE", label: "Done" }]);
  });

  it("passes a card's open request up to the board", () => {
    const element = render(COLUMN);
    const handler = jest.fn();
    element.addEventListener("cardopen", handler);
    element.shadowRoot
      .querySelector("c-pmimp-card")
      .dispatchEvent(new CustomEvent("cardopen", { detail: { itemId: "a1" } }));
    expect(handler.mock.calls[0][0].detail).toEqual({ itemId: "a1" });
  });
});
