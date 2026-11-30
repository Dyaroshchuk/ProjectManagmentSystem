import { api, wire } from "lwc";
import LightningModal from "lightning/modal";
import LightningConfirm from "lightning/confirm";
import getItem from "@salesforce/apex/WorkItemController.getItem";
import createItem from "@salesforce/apex/WorkItemController.createItem";
import updateItem from "@salesforce/apex/WorkItemController.updateItem";
import previewArchive from "@salesforce/apex/WorkItemController.previewArchive";
import archiveItem from "@salesforce/apex/WorkItemController.archiveItem";
import getAssignees from "@salesforce/apex/WorkItemController.getAssignees";
import { labels, format } from "c/pmimpLabels";
import { reduceError } from "c/pmimpErrors";

const PRIORITIES = ["Lowest", "Low", "Medium", "High", "Highest"];

/**
 * Create or edit a work item, add subtasks, archive it. Open with
 * PmimpItemModal.open({ size: "small", projectId, statuses, itemId? }); it closes with
 * { saved: WorkItemDto } or { archived: itemId }, or nothing when cancelled.
 * A save that would reopen a DONE parent asks first and retries with the confirmation.
 */
export default class PmimpItemModal extends LightningModal {
  /** Project of a new item */
  @api projectId;
  /** Item to edit; empty to create */
  @api itemId;
  /** Columns [{ statusKey, label }] for the status picker */
  @api statuses = [];
  /** True when the board is read-only */
  @api readOnly = false;

  labels = labels;
  fields = {
    title: "",
    description: "",
    statusKey: "",
    priority: "",
    assigneeId: "",
    dueAt: null
  };
  itemKey;
  lastModifiedAt;
  subtasks = [];
  canEdit = true;
  newSubtaskTitle = "";
  isBusy = false;
  errorMessage;
  members = [];

  @wire(getAssignees, { projectId: "$projectId" })
  receiveAssignees({ data }) {
    if (data) {
      this.members = data;
    }
  }

  connectedCallback() {
    if (this.itemId) {
      this.load();
    }
  }

  get isEdit() {
    return Boolean(this.itemId);
  }

  get heading() {
    return this.isEdit
      ? format(labels.modalEditTitle, this.itemKey || "")
      : labels.modalNewTitle;
  }

  get isReadOnly() {
    return this.readOnly || !this.canEdit;
  }

  get statusOptions() {
    return (this.statuses || []).map((status) => ({
      label: status.label,
      value: status.statusKey
    }));
  }

  get priorityOptions() {
    return [
      { label: labels.fieldNone, value: "" },
      ...PRIORITIES.map((value) => ({ label: value, value }))
    ];
  }

  get assigneeOptions() {
    return [
      { label: labels.fieldNone, value: "" },
      ...this.members.map((member) => ({
        label: member.name,
        value: member.userId
      }))
    ];
  }

  get hasSubtasks() {
    return this.subtasks.length > 0;
  }

  async load() {
    this.isBusy = true;
    try {
      const detail = await getItem({ itemId: this.itemId });
      const { item } = detail;
      this.itemKey = item.key;
      this.lastModifiedAt = item.lastModifiedAt;
      this.canEdit = detail.canEdit;
      this.subtasks = detail.subtasks;
      this.fields = {
        title: item.title || "",
        description: detail.description || "",
        statusKey: item.statusKey || "",
        priority: item.priority || "",
        assigneeId: item.assigneeId || "",
        dueAt: item.dueAt || null
      };
    } catch (error) {
      this.errorMessage = reduceError(error).message;
    } finally {
      this.isBusy = false;
    }
  }

  handleFieldChange(event) {
    const field = event.target.dataset.field;
    this.fields = { ...this.fields, [field]: event.detail.value };
  }

  handleSubtaskTitleChange(event) {
    this.newSubtaskTitle = event.detail.value;
  }

  handleCancel() {
    this.close();
  }

  async handleSave() {
    const title = this.template.querySelector('[data-field="title"]');
    if (title && title.reportValidity() === false) {
      return;
    }
    const saved = await this.run((confirmParentReopen) => {
      const input = this.input(confirmParentReopen);
      return this.isEdit ? updateItem({ input }) : createItem({ input });
    });
    if (saved) {
      this.close({ saved });
    }
  }

  async handleAddSubtask() {
    const title = this.newSubtaskTitle.trim();
    if (!title) {
      return;
    }
    const subtask = await this.run((confirmParentReopen) =>
      createItem({
        input: { parentId: this.itemId, title, confirmParentReopen }
      })
    );
    if (subtask) {
      this.subtasks = [...this.subtasks, subtask];
      this.newSubtaskTitle = "";
    }
  }

  async handleArchive() {
    let count;
    try {
      count = await previewArchive({ itemId: this.itemId });
    } catch (error) {
      this.errorMessage = reduceError(error).message;
      return;
    }
    const confirmed = await LightningConfirm.open({
      label: labels.modalArchiveTitle,
      message:
        count > 0
          ? format(labels.modalArchiveConfirmSubtasks, this.itemKey, count)
          : format(labels.modalArchiveConfirm, this.itemKey),
      theme: "warning"
    });
    if (!confirmed) {
      return;
    }
    const archived = await this.run(() => archiveItem({ itemId: this.itemId }));
    if (archived !== undefined) {
      this.close({ archived: this.itemId });
    }
  }

  input(confirmParentReopen) {
    const { title, description, statusKey, priority, assigneeId, dueAt } =
      this.fields;
    return {
      id: this.itemId || null,
      projectId: this.itemId ? null : this.projectId,
      title,
      description,
      statusKey: statusKey || null,
      priority: priority || null,
      assigneeId: assigneeId || null,
      dueAt: dueAt || null,
      lastModifiedAt: this.lastModifiedAt || null,
      confirmParentReopen
    };
  }

  // Runs a save; on CONFIRMATION_REQUIRED asks and runs it again confirmed. Returns the
  // result, or undefined after showing the error.
  async run(call) {
    this.isBusy = true;
    this.errorMessage = undefined;
    try {
      return await call(false);
    } catch (error) {
      const reason = reduceError(error);
      if (reason.code !== "CONFIRMATION_REQUIRED") {
        this.errorMessage = reason.message;
        return undefined;
      }
      const confirmed = await LightningConfirm.open({
        label: labels.reopenTitle,
        message: reason.message,
        theme: "warning"
      });
      if (!confirmed) {
        return undefined;
      }
      try {
        return await call(true);
      } catch (retryError) {
        this.errorMessage = reduceError(retryError).message;
        return undefined;
      }
    } finally {
      this.isBusy = false;
    }
  }
}
