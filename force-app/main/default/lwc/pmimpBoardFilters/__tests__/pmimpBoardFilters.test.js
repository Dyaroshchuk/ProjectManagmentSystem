import { createElement } from "lwc";
import PmimpBoardFilters from "c/pmimpBoardFilters";

function render() {
  const element = createElement("c-pmimp-board-filters", {
    is: PmimpBoardFilters
  });
  element.assignees = [{ value: "u1", label: "Ada" }];
  document.body.appendChild(element);
  return element;
}

describe("c-pmimp-board-filters", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("offers All assignees first", () => {
    const combobox = render().shadowRoot.querySelector("lightning-combobox");
    expect(combobox.options).toEqual([
      { label: "c.PMIMP_Filter_All_Assignees", value: "" },
      { value: "u1", label: "Ada" }
    ]);
  });

  it("reports an assignee and clears it again", () => {
    const element = render();
    const handler = jest.fn();
    element.addEventListener("filterchange", handler);
    const combobox = element.shadowRoot.querySelector("lightning-combobox");
    combobox.dispatchEvent(
      new CustomEvent("change", { detail: { value: "u1" } })
    );
    combobox.dispatchEvent(
      new CustomEvent("change", { detail: { value: "" } })
    );
    expect(handler.mock.calls.map((call) => call[0].detail)).toEqual([
      { assigneeId: "u1", mineOnly: false },
      { assigneeId: null, mineOnly: false }
    ]);
  });

  it("My items wins over the assignee and disables the picker", async () => {
    const element = render();
    const handler = jest.fn();
    element.addEventListener("filterchange", handler);
    const root = element.shadowRoot;
    root
      .querySelector("lightning-combobox")
      .dispatchEvent(new CustomEvent("change", { detail: { value: "u1" } }));
    const toggle = root.querySelector("lightning-input");
    toggle.checked = true;
    toggle.dispatchEvent(new CustomEvent("change"));
    await Promise.resolve();
    expect(handler.mock.calls[1][0].detail).toEqual({
      assigneeId: null,
      mineOnly: true
    });
    expect(root.querySelector("lightning-combobox").disabled).toBe(true);
  });
});
