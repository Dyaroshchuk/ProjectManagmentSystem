import { createElement } from "lwc";
import PmimpWorkflowEditor from "c/pmimpWorkflowEditor";
import getWorkflow from "@salesforce/apex/WorkflowController.getWorkflow";
import saveWorkflow from "@salesforce/apex/WorkflowController.saveWorkflow";
import getTemplates from "@salesforce/apex/WorkflowController.getTemplates";

jest.mock(
  "@salesforce/apex/WorkflowController.getTemplates",
  () => {
    const { createApexTestWireAdapter } = require("@salesforce/sfdx-lwc-jest");
    return { default: createApexTestWireAdapter(jest.fn()) };
  },
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkflowController.getWorkflow",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/WorkflowController.saveWorkflow",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const PROJECT_ID = "a02000000000001AAA";
const WORKFLOW = {
  projectId: PROJECT_ID,
  version: 3,
  templateKey: "Simple",
  canEdit: true,
  definition: {
    schemaVersion: 1,
    defaultStatus: "TODO",
    statuses: [
      { key: "TODO", label: "To Do", category: "NOT_STARTED", order: 1 },
      { key: "DONE", label: "Done", category: "DONE", order: 2 }
    ],
    transitions: null
  }
};

function flush() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

async function render(workflow = WORKFLOW) {
  getWorkflow.mockResolvedValue(workflow);
  const element = createElement("c-pmimp-workflow-editor", {
    is: PmimpWorkflowEditor
  });
  element.recordId = PROJECT_ID;
  document.body.appendChild(element);
  await flush();
  return element;
}

async function expand(element) {
  element.shadowRoot.querySelector(".toggle").click();
  await flush();
  return element.shadowRoot;
}

function apexError(code, message, details) {
  return { body: { message: JSON.stringify({ code, message, details }) } };
}

describe("c-pmimp-workflow-editor", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("shows nothing to someone who can't edit the workflow", async () => {
    const element = await render({ ...WORKFLOW, canEdit: false });
    expect(element.shadowRoot.querySelector("lightning-card")).toBeNull();
  });

  it("shows nothing when the workflow can't be loaded", async () => {
    getWorkflow.mockRejectedValue(apexError("NOT_FOUND", "No access"));
    const element = createElement("c-pmimp-workflow-editor", {
      is: PmimpWorkflowEditor
    });
    element.recordId = PROJECT_ID;
    document.body.appendChild(element);
    await flush();
    expect(element.shadowRoot.querySelector("lightning-card")).toBeNull();
  });

  it("lists the statuses with saved keys locked", async () => {
    const element = await render();
    expect(getWorkflow).toHaveBeenCalledWith({ projectId: PROJECT_ID });
    const root = await expand(element);
    const rows = root.querySelectorAll(".status-row");
    expect(rows.length).toBe(2);
    expect(rows[0].querySelector('[data-field="key"]').disabled).toBe(true);
    expect(root.querySelector(".default-status").value).toBe("TODO");
    expect(root.querySelector(".transitions")).toBeNull();

    root.querySelector(".add-status").click();
    await flush();
    const added = root.querySelectorAll(".status-row")[2];
    expect(added.querySelector('[data-field="key"]').disabled).toBe(false);
  });

  it("saves the edited definition with its version and refreshes the page", async () => {
    saveWorkflow.mockResolvedValue({ ...WORKFLOW, version: 4 });
    const element = await render();
    const refresh = jest.fn();
    const toast = jest.fn();
    element.addEventListener("lightning__refresh", refresh);
    element.addEventListener("lightning__showtoast", toast);
    const root = await expand(element);

    const label = root.querySelector('.status-row [data-field="label"]');
    label.dispatchEvent(
      new CustomEvent("change", { detail: { value: "Backlog" } })
    );
    const restrict = root.querySelector(".restrict");
    restrict.checked = true;
    restrict.dispatchEvent(new CustomEvent("change"));
    await flush();
    expect(root.querySelector(".transitions")).not.toBeNull();
    root.querySelector(".save").click();
    await flush();

    const { request } = saveWorkflow.mock.calls[0][0];
    expect(request.projectId).toBe(PROJECT_ID);
    expect(request.version).toBe(3);
    const definition = JSON.parse(request.definitionJson);
    expect(definition.statuses[0].label).toBe("Backlog");
    expect(definition.transitions).toEqual({ TODO: [], DONE: [] });
    expect(refresh).toHaveBeenCalled();
    expect(toast.mock.calls[0][0].detail.variant).toBe("success");
    expect(root.querySelector(".version").textContent.trim()).toBe(
      "c.PMIMP_Workflow_Version"
    );
  });

  it("lists every validation problem", async () => {
    saveWorkflow.mockRejectedValue(
      apexError("VALIDATION", "First", { errors: ["First", "Second"] })
    );
    const root = await expand(await render());
    root.querySelector(".save").click();
    await flush();
    const items = [...root.querySelectorAll(".errors li")].map((li) =>
      li.textContent.trim()
    );
    expect(items).toEqual(["First", "Second"]);
    expect(root.querySelector(".reload")).toBeNull();
  });

  it("offers a reload when someone else saved first", async () => {
    saveWorkflow.mockRejectedValue(apexError("CONFLICT", "Reload it.", {}));
    const root = await expand(await render());
    root.querySelector(".save").click();
    await flush();
    root.querySelector(".reload").click();
    await flush();
    expect(getWorkflow).toHaveBeenCalledTimes(2);
  });

  it("asks where items of removed statuses go and saves again", async () => {
    saveWorkflow
      .mockRejectedValueOnce(
        apexError("STATUS_IN_USE", "In use", {
          statuses: { TODO: 4 },
          targets: [
            { key: "IDEA", label: "Idea" },
            { key: "PUBLISHED", label: "Published" }
          ]
        })
      )
      .mockResolvedValueOnce({
        ...WORKFLOW,
        templateKey: "Content",
        version: 4
      });
    const element = await render();
    getTemplates.emit([
      { key: "Simple", label: "Simple" },
      { key: "Content", label: "Content" }
    ]);
    const root = await expand(element);

    const template = root.querySelector(".template");
    template.dispatchEvent(
      new CustomEvent("change", { detail: { value: "Content" } })
    );
    await flush();
    root.querySelector(".apply-template").click();
    await flush();
    expect(saveWorkflow.mock.calls[0][0].request).toEqual(
      expect.objectContaining({ templateKey: "Content", definitionJson: null })
    );

    const target = root.querySelector(".mapping-target");
    expect(target.options).toEqual([
      { value: "IDEA", label: "Idea" },
      { value: "PUBLISHED", label: "Published" }
    ]);
    target.dispatchEvent(
      new CustomEvent("change", { detail: { value: "IDEA" } })
    );
    await flush();
    root.querySelector(".save-mapping").click();
    await flush();
    expect(saveWorkflow.mock.calls[1][0].request).toEqual(
      expect.objectContaining({
        templateKey: "Content",
        statusMapping: { TODO: "IDEA" }
      })
    );
    expect(root.querySelector(".mapping")).toBeNull();
  });

  it("reorders and removes statuses before saving", async () => {
    saveWorkflow.mockResolvedValue(WORKFLOW);
    const root = await expand(await render());
    root.querySelectorAll(".move-down")[0].click();
    await flush();
    root.querySelectorAll(".remove")[1].click(); // TODO, now second
    await flush();
    root.querySelector(".save").click();
    await flush();
    const definition = JSON.parse(
      saveWorkflow.mock.calls[0][0].request.definitionJson
    );
    expect(definition.statuses.map((status) => status.key)).toEqual(["DONE"]);
  });
});
