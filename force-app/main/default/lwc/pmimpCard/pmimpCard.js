import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { labels } from "c/pmimpLabels";

/**
 * One card on the board: key, title, priority, assignee, due date, and for a subtask the
 * Subtask badge with its parent's key and title. Clicking the key opens the item; the
 * card can be dragged to another place unless the board is read-only.
 */
export default class PmimpCard extends NavigationMixin(LightningElement) {
  /** WorkItemDto */
  @api item;
  /** True when the board is read-only (no dragging) */
  @api readOnly = false;

  labels = labels;
  isDragging = false;

  get draggable() {
    return this.readOnly ? "false" : "true";
  }

  get cardClass() {
    return `card slds-box slds-box_x-small slds-theme_default${
      this.isDragging ? " dragging" : ""
    }`;
  }

  handleDragStart(event) {
    if (this.readOnly) {
      event.preventDefault();
      return;
    }
    event.dataTransfer.setData("text/plain", this.item.id);
    event.dataTransfer.effectAllowed = "move";
    this.isDragging = true;
  }

  handleDragEnd() {
    this.isDragging = false;
  }

  get assigneeName() {
    return this.item?.assigneeName || labels.unassigned;
  }

  get hasDue() {
    return Boolean(this.item?.dueAt);
  }

  get parentText() {
    const { parentKey, parentTitle } = this.item || {};
    return [parentKey, parentTitle].filter(Boolean).join(" ");
  }

  get priorityClass() {
    const priority = (this.item?.priority || "").toLowerCase();
    return `priority priority_${priority}`;
  }

  handleOpen(event) {
    event.preventDefault();
    this[NavigationMixin.Navigate]({
      type: "standard__recordPage",
      attributes: {
        recordId: this.item.id,
        objectApiName: "Work_Item__c",
        actionName: "view"
      }
    });
  }
}
