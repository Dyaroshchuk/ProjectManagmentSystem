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
});
