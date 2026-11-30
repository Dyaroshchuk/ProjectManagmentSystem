import { LightningElement, api, wire } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { RefreshEvent } from "lightning/refresh";
import getWorkflow from "@salesforce/apex/WorkflowController.getWorkflow";
import saveWorkflow from "@salesforce/apex/WorkflowController.saveWorkflow";
import getTemplates from "@salesforce/apex/WorkflowController.getTemplates";
import { labels, format } from "c/pmimpLabels";
import { reduceError } from "c/pmimpErrors";
import {
  CATEGORIES,
  toModel,
  toDefinition,
  addStatus,
  removeStatus,
  moveStatus,
  updateStatus,
  setTransition,
  matrix
} from "c/pmimpWorkflowModel";

const CATEGORY_LABELS = {
  NOT_STARTED: labels.categoryNotStarted,
  IN_PROGRESS: labels.categoryInProgress,
  DONE: labels.categoryDone
};

/**
 * Workflow editor on the Project record page, for the workspace Owner and Admins only
 * (others see nothing): statuses (add, remove, reorder, name, category, color), the
 * default status, the transition matrix, and switching template. A save that removes
 * statuses still in use asks where their items go (STATUS_IN_USE) and saves again with
 * that mapping; a stale version (CONFLICT) offers a reload. After a save it fires a
 * RefreshEvent so the board reloads.
 */
export default class PmimpWorkflowEditor extends LightningElement {
  /** Project__c record ID (from the record page) */
  @api recordId;

  labels = labels;
  workflow;
  model;
  isExpanded = false;
  isBusy = false;
  errors = [];
  isConflict = false;
  /** STATUS_IN_USE prompt: { request, rows: [{ key, count, text, target }], options } */
  mapping;
  templates = [];
  templateKey = "";

  @wire(getTemplates)
  receiveTemplates({ data }) {
    if (data) {
      this.templates = data;
    }
  }

  connectedCallback() {
    this.load();
  }

  async load() {
    this.isBusy = true;
    try {
      this.workflow = await getWorkflow({ projectId: this.recordId });
      this.model = toModel(this.workflow.definition);
      this.templateKey = this.workflow.templateKey || "";
      this.errors = [];
      this.isConflict = false;
      this.mapping = undefined;
    } catch {
      // no access or no workflow: the editor stays hidden
      this.workflow = undefined;
    } finally {
      this.isBusy = false;
    }
  }

  // ---- view ------------------------------------------------------------------------

  get canEdit() {
    return Boolean(this.workflow?.canEdit);
  }

  get versionText() {
    return format(labels.workflowVersion, this.workflow?.version ?? "");
  }

  get toggleLabel() {
    return this.isExpanded ? labels.workflowHide : labels.workflowEdit;
  }

  get rows() {
    const last = this.model.statuses.length - 1;
    return this.model.statuses.map((status, index) => ({
      ...status,
      isFirst: index === 0,
      isLast: index === last,
      keyLocked: !status.isNew
    }));
  }

  get categoryOptions() {
    return CATEGORIES.map((value) => ({
      value,
      label: CATEGORY_LABELS[value]
    }));
  }

  get statusOptions() {
    return this.model.statuses.map((status) => ({
      value: status.key,
      label: status.label || status.key
    }));
  }

  get templateOptions() {
    return this.templates.map((template) => ({
      value: template.key,
      label: template.label
    }));
  }

  get matrixRows() {
    return matrix(this.model);
  }

  get hasErrors() {
    return this.errors.length > 0;
  }

  // ---- editing -----------------------------------------------------------------------

  handleToggle() {
    this.isExpanded = !this.isExpanded;
  }

  handleStatusChange(event) {
    const { uid, field } = event.target.dataset;
    this.model = updateStatus(this.model, uid, field, event.detail.value);
  }

  handleAddStatus() {
    this.model = addStatus(this.model);
  }

  handleRemoveStatus(event) {
    this.model = removeStatus(this.model, event.target.dataset.uid);
  }

  handleMoveUp(event) {
    this.model = moveStatus(this.model, event.target.dataset.uid, -1);
  }

  handleMoveDown(event) {
    this.model = moveStatus(this.model, event.target.dataset.uid, 1);
  }

  handleDefaultChange(event) {
    this.model = { ...this.model, defaultStatus: event.detail.value };
  }

  handleRestrictChange(event) {
    this.model = { ...this.model, restricted: event.target.checked };
  }

  handleTransitionChange(event) {
    const { from, to } = event.target.dataset;
    this.model = setTransition(this.model, from, to, event.target.checked);
  }

  handleTemplateChange(event) {
    this.templateKey = event.detail.value;
  }

  handleMappingChange(event) {
    const key = event.target.dataset.key;
    this.mapping = {
      ...this.mapping,
      rows: this.mapping.rows.map((row) => {
        return row.key === key ? { ...row, target: event.detail.value } : row;
      })
    };
  }

  // ---- saving ------------------------------------------------------------------------

  handleSave() {
    this.save({
      definitionJson: JSON.stringify(toDefinition(this.model))
    });
  }

  handleApplyTemplate() {
    if (this.templateKey) {
      this.save({ templateKey: this.templateKey });
    }
  }

  handleSaveWithMapping() {
    const statusMapping = {};
    this.mapping.rows.forEach((row) => {
      if (row.target) {
        statusMapping[row.key] = row.target;
      }
    });
    this.save({ ...this.mapping.request, statusMapping });
  }

  handleReload() {
    this.load();
  }

  async save(change) {
    const request = {
      projectId: this.recordId,
      version: this.workflow.version,
      definitionJson: null,
      templateKey: null,
      statusMapping: null,
      ...change
    };
    this.isBusy = true;
    this.errors = [];
    this.isConflict = false;
    try {
      this.workflow = await saveWorkflow({ request });
      this.model = toModel(this.workflow.definition);
      this.templateKey = this.workflow.templateKey || "";
      this.mapping = undefined;
      this.dispatchEvent(
        new ShowToastEvent({ title: labels.workflowSaved, variant: "success" })
      );
      this.dispatchEvent(new RefreshEvent());
    } catch (error) {
      this.showSaveError(reduceError(error), request);
    } finally {
      this.isBusy = false;
    }
  }

  showSaveError(reason, request) {
    if (reason.code === "STATUS_IN_USE") {
      const counts = reason.details.statuses || {};
      const options = (reason.details.targets || []).map((target) => ({
        value: target.key,
        label: target.label || target.key
      }));
      this.mapping = {
        request,
        options,
        rows: Object.keys(counts).map((key) => ({
          key,
          count: counts[key],
          text: format(labels.workflowMappingItem, key, counts[key]),
          target: ""
        }))
      };
      return;
    }
    this.isConflict = reason.code === "CONFLICT";
    this.errors = Array.isArray(reason.details?.errors)
      ? reason.details.errors
      : [reason.message];
  }
}
