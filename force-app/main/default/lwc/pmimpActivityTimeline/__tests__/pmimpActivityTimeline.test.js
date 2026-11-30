import { createElement } from "lwc";
import PmimpActivityTimeline, {
  describe as describeEntry
} from "c/pmimpActivityTimeline";
import getItemActivity from "@salesforce/apex/ActivityController.getItemActivity";

jest.mock(
  "@salesforce/apex/ActivityController.getItemActivity",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const ITEM_ID = "a03000000000001AAA";
const PAGE = {
  entries: [
    {
      id: "l3",
      action: "Status_Changed",
      fieldName: "Status_Key__c",
      oldValue: "To Do",
      newValue: "In Progress",
      actorName: "Ada",
      occurredAt: "2026-11-30T10:02:00.000Z"
    },
    {
      id: "l2",
      action: "Updated",
      fieldName: "Due_At__c",
      fieldLabel: "Due At",
      oldValue: null,
      newValue: "2027-01-15T09:00:00.000Z",
      valueType: "datetime",
      actorName: "Ada",
      occurredAt: "2026-11-30T10:01:00.000Z"
    },
    {
      id: "l1",
      action: "Created",
      actorName: null,
      occurredAt: "2026-11-30T10:00:00.000Z"
    }
  ],
  hasMore: true,
  nextOffset: 3
};

function flush() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

async function render() {
  const element = createElement("c-pmimp-activity-timeline", {
    is: PmimpActivityTimeline
  });
  element.recordId = ITEM_ID;
  document.body.appendChild(element);
  await flush();
  return element;
}

describe("c-pmimp-activity-timeline", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("lists the history newest first", async () => {
    getItemActivity.mockResolvedValue(PAGE);
    const element = await render();
    expect(getItemActivity).toHaveBeenCalledWith({
      workItemId: ITEM_ID,
      pageSize: 50,
      offset: 0
    });
    const entries = element.shadowRoot.querySelectorAll(".entry");
    expect(entries.length).toBe(3);
    expect(entries[0].querySelector(".actor").textContent).toBe("Ada");
    expect(entries[2].querySelector(".actor").textContent).toBe(
      "c.PMIMP_Timeline_Someone"
    );
    const due = entries[1].querySelectorAll(
      ".change lightning-formatted-date-time"
    );
    expect(due.length).toBe(2);
    expect(due[1].value).toBe("2027-01-15T09:00:00.000Z");
  });

  it("loads older entries on Show more", async () => {
    getItemActivity.mockResolvedValueOnce(PAGE).mockResolvedValueOnce({
      entries: [
        { id: "l0", action: "Archived", occurredAt: "2026-11-29T10:00:00.000Z" }
      ],
      hasMore: false,
      nextOffset: null
    });
    const element = await render();
    element.shadowRoot.querySelector(".show-more").click();
    await flush();
    expect(getItemActivity.mock.calls[1][0].offset).toBe(3);
    expect(element.shadowRoot.querySelectorAll(".entry").length).toBe(4);
    expect(element.shadowRoot.querySelector(".show-more")).toBeNull();
  });

  it("says when there is nothing yet, and shows errors", async () => {
    getItemActivity.mockResolvedValue({ entries: [], hasMore: false });
    let element = await render();
    expect(element.shadowRoot.querySelector(".empty").textContent).toBe(
      "c.PMIMP_Timeline_Empty"
    );
    document.body.removeChild(element);

    getItemActivity.mockRejectedValue({
      body: {
        message: JSON.stringify({ code: "NOT_FOUND", message: "No access" })
      }
    });
    element = await render();
    expect(element.shadowRoot.querySelector(".error").textContent).toBe(
      "No access"
    );
  });

  it("reloads from the newest entry on Refresh", async () => {
    getItemActivity.mockResolvedValue(PAGE);
    const element = await render();
    element.shadowRoot.querySelector(".refresh").click();
    await flush();
    expect(getItemActivity.mock.calls[1][0].offset).toBe(0);
    expect(element.shadowRoot.querySelectorAll(".entry").length).toBe(3);
  });
});

describe("c-pmimp-activity-timeline describe", () => {
  it("phrases each action", () => {
    const text = (entry) => describeEntry({ actorName: "Ada", ...entry }).text;
    expect(text({ action: "Created" })).toBe("c.PMIMP_Activity_Created");
    expect(text({ action: "Moved" })).toBe("c.PMIMP_Activity_Moved");
    expect(text({ action: "Archived" })).toBe("c.PMIMP_Activity_Archived");
    expect(text({ action: "Restored" })).toBe("c.PMIMP_Activity_Restored");
    expect(text({ action: "Assigned", newValue: "Bo" })).toBe(
      "c.PMIMP_Activity_Assigned"
    );
    expect(text({ action: "Assigned", newValue: null })).toBe(
      "c.PMIMP_Activity_Unassigned"
    );
    expect(text({ action: "Status_Changed" })).toBe(
      "c.PMIMP_Activity_Status_Changed"
    );
  });

  it("shows old and new values only for plain field changes", () => {
    const update = describeEntry({
      action: "Updated",
      fieldName: "Title__c",
      oldValue: null,
      newValue: "New"
    });
    expect(update.showChange).toBe(true);
    expect(update.oldText).toBe("c.PMIMP_Timeline_Empty_Value");
    expect(update.newText).toBe("New");
    expect(describeEntry({ action: "Created" }).showChange).toBe(false);
    expect(describeEntry({ action: "Weird" }).icon).toBe("utility:edit");
  });
});
