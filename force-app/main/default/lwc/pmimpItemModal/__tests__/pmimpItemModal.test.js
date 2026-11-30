import { createElement } from "lwc";
import PmimpItemModal from "c/pmimpItemModal";
import LightningConfirm from "lightning/confirm";
import getItem from "@salesforce/apex/WorkItemController.getItem";
import createItem from "@salesforce/apex/WorkItemController.createItem";
import updateItem from "@salesforce/apex/WorkItemController.updateItem";
import previewArchive from "@salesforce/apex/WorkItemController.previewArchive";
import archiveItem from "@salesforce/apex/WorkItemController.archiveItem";
import getAssignees from "@salesforce/apex/WorkItemController.getAssignees";

jest.mock(
  "@salesforce/apex/WorkItemController.getAssignees",
  () => {
    const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
    return { default: createApexTestWireAdapter(jest.fn()) };
  },
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkItemController.getItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkItemController.createItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkItemController.updateItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkItemController.previewArchive",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkItemController.archiveItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const PROJECT_ID = "a02000000000001AAA";
const ITEM_ID = "a03000000000001AAA";
const STATUSES = [
  { statusKey: "TODO", label: "To Do" },
  { statusKey: "DONE", label: "Done" }
];
const DETAIL = {
  item: {
    id: ITEM_ID,
    key: "WEB-1",
    title: "Write docs",
    projectId: PROJECT_ID,
    statusKey: "TODO",
    priority: "High",
    assigneeId: "005000000000001AAA",
    dueAt: "2027-01-15T09:00:00.000Z",
    lastModifiedAt: "2026-11-30T10:00:00.000Z"
  },
  description: "All of them",
  subtasks: [{ id: "s1", key: "WEB-2", title: "Step one" }],
  canEdit: true
};

function flush() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

async function render(props = {}) {
  const element = createElement("c-pmimp-item-modal", { is: PmimpItemModal });
  Object.assign(element, { projectId: PROJECT_ID, statuses: STATUSES }, props);
  const closed = jest.fn();
  element.addEventListener("close", closed);
  document.body.appendChild(element);
  await flush();
  return { element, closed, root: element.shadowRoot };
}

function field(root, name) {
  return root.querySelector(`[data-field="${name}"]`);
}

function change(target, value) {
  target.dispatchEvent(new CustomEvent("change", { detail: { value } }));
}

function apexError(code, message) {
  return { body: { message: JSON.stringify({ code, message }) } };
}

describe("c-pmimp-item-modal", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
    jest.restoreAllMocks();
  });

  it("creates a new item and closes with it", async () => {
    createItem.mockResolvedValue({ id: "new", key: "WEB-9" });
    const { root, closed } = await render();
    expect(root.querySelector("lightning-modal-header").label).toBe(
      "c.PMIMP_Modal_New_Title"
    );
    expect(root.querySelector(".archive")).toBeNull();
    expect(root.querySelector(".subtasks")).toBeNull();

    change(field(root, "title"), "Write docs");
    change(field(root, "priority"), "High");
    await flush();
    root.querySelector(".save").click();
    await flush();

    expect(createItem).toHaveBeenCalledWith({
      input: expect.objectContaining({
        id: null,
        projectId: PROJECT_ID,
        title: "Write docs",
        priority: "High",
        statusKey: null,
        assigneeId: null,
        confirmParentReopen: false
      })
    });
    expect(closed.mock.calls[0][0].detail).toEqual({
      saved: { id: "new", key: "WEB-9" }
    });
  });

  it("loads an item, edits it with its version and closes", async () => {
    getItem.mockResolvedValue(DETAIL);
    updateItem.mockResolvedValue({ ...DETAIL.item, title: "Renamed" });
    const { root, closed } = await render({ itemId: ITEM_ID });

    expect(getItem).toHaveBeenCalledWith({ itemId: ITEM_ID });
    expect(field(root, "title").value).toBe("Write docs");
    expect(field(root, "description").value).toBe("All of them");
    expect(field(root, "statusKey").value).toBe("TODO");
    expect(root.querySelectorAll(".subtask").length).toBe(1);

    change(field(root, "title"), "Renamed");
    await flush();
    root.querySelector(".save").click();
    await flush();
    expect(updateItem.mock.calls[0][0].input).toEqual(
      expect.objectContaining({
        id: ITEM_ID,
        projectId: null,
        title: "Renamed",
        lastModifiedAt: DETAIL.item.lastModifiedAt
      })
    );
    expect(closed.mock.calls[0][0].detail.saved.title).toBe("Renamed");
  });

  it("shows the server's message and stays open", async () => {
    createItem.mockRejectedValue(
      apexError("VALIDATION", "Give the item a title.")
    );
    const { root, closed } = await render();
    root.querySelector(".save").click();
    await flush();
    expect(root.querySelector(".error").textContent.trim()).toBe(
      "Give the item a title."
    );
    expect(closed).not.toHaveBeenCalled();
  });

  it("asks before reopening a parent and saves again confirmed", async () => {
    getItem.mockResolvedValue({ ...DETAIL, subtasks: [] });
    createItem
      .mockRejectedValueOnce(
        apexError("CONFIRMATION_REQUIRED", "Reopens WEB-1.")
      )
      .mockResolvedValueOnce({ id: "s9", key: "WEB-9", title: "Late step" });
    const confirm = jest
      .spyOn(LightningConfirm, "open")
      .mockResolvedValue(true);
    const { root } = await render({ itemId: ITEM_ID });

    change(root.querySelector(".new-subtask"), "Late step");
    await flush();
    root.querySelector(".add-subtask").click();
    await flush();

    expect(confirm).toHaveBeenCalledWith(
      expect.objectContaining({ message: "Reopens WEB-1." })
    );
    expect(createItem.mock.calls.map((call) => call[0].input)).toEqual([
      { parentId: ITEM_ID, title: "Late step", confirmParentReopen: false },
      { parentId: ITEM_ID, title: "Late step", confirmParentReopen: true }
    ]);
    expect(root.querySelectorAll(".subtask").length).toBe(1);
    expect(root.querySelector(".new-subtask").value).toBe("");
  });

  it("warns about the subtasks before archiving", async () => {
    getItem.mockResolvedValue(DETAIL);
    previewArchive.mockResolvedValue(2);
    archiveItem.mockResolvedValue(2);
    const confirm = jest
      .spyOn(LightningConfirm, "open")
      .mockResolvedValue(true);
    const { root, closed } = await render({ itemId: ITEM_ID });

    root.querySelector(".archive").click();
    await flush();
    expect(confirm.mock.calls[0][0].message).toBe(
      "c.PMIMP_Modal_Archive_Confirm_Subtasks"
    );
    expect(archiveItem).toHaveBeenCalledWith({ itemId: ITEM_ID });
    expect(closed.mock.calls[0][0].detail).toEqual({ archived: ITEM_ID });
  });

  it("keeps the item when archiving is declined", async () => {
    getItem.mockResolvedValue(DETAIL);
    previewArchive.mockResolvedValue(0);
    const confirm = jest
      .spyOn(LightningConfirm, "open")
      .mockResolvedValue(false);
    const { root, closed } = await render({ itemId: ITEM_ID });

    root.querySelector(".archive").click();
    await flush();
    expect(confirm.mock.calls[0][0].message).toBe(
      "c.PMIMP_Modal_Archive_Confirm"
    );
    expect(archiveItem).not.toHaveBeenCalled();
    expect(closed).not.toHaveBeenCalled();
  });

  it("is read-only for someone who can't edit", async () => {
    getItem.mockResolvedValue({ ...DETAIL, canEdit: false });
    const { root } = await render({ itemId: ITEM_ID });
    expect(field(root, "title").disabled).toBe(true);
    expect(root.querySelector(".save").disabled).toBe(true);
    expect(root.querySelector(".archive")).toBeNull();
    expect(root.querySelector(".add-subtask")).toBeNull();
  });

  it("offers the project's members as assignees", async () => {
    const { root } = await render();
    getAssignees.emit([{ userId: "u1", name: "Ada", role: "Member" }]);
    await flush();
    expect(field(root, "assigneeId").options).toEqual([
      { label: "c.PMIMP_Field_None", value: "" },
      { label: "Ada", value: "u1" }
    ]);
  });

  it("closes without a result on Cancel", async () => {
    const { root, closed } = await render();
    root.querySelector(".cancel").click();
    expect(closed.mock.calls[0][0].detail).toBeNull();
  });
});
