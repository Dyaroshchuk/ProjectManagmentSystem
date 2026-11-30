import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { labels, format } from "c/pmimpLabels";

/**
 * One card on the board: key, title, priority, assignee, due date, and for a subtask the
 * Subtask badge with its parent's key and title. Clicking the key opens the item; the
 * card can be dragged to another place unless the board is read-only; clicking the title
 * fires `cardopen` { itemId } (the board opens the item modal). The "Move to..."
 * menu does the same from the keyboard: it fires `cardaction` with { itemId, action }
 * where action is "up", "down" or "status", plus statusKey for "status".
 */
export default class PmimpCard extends NavigationMixin(LightningElement) {
  /** WorkItemDto */
  @api item;
  /** True when the board is read-only (no dragging) */
  @api readOnly = false;
  /** Board columns [{ statusKey, label }] for the "Move to..." menu */
  @api statuses = [];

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

  get showMenu() {
    return !this.readOnly;
  }

  // Move up / down, then one entry per other column.
  get menuItems() {
    const items = [
      { value: "up", label: labels.moveUp },
      { value: "down", label: labels.moveDown }
    ];
    (this.statuses || [])
      .filter((status) => status.statusKey !== this.item?.statusKey)
      .forEach((status) =>
        items.push({
          value: `status:${status.statusKey}`,
          label: format(labels.moveTo, status.label)
        })
      );
    return items;
  }

  handleEdit() {
    this.dispatchEvent(
      new CustomEvent("cardopen", { detail: { itemId: this.item.id } })
    );
  }

  handleMenuSelect(event) {
    const value = event.detail.value;
    const detail = { itemId: this.item.id };
    if (value.startsWith("status:")) {
      detail.action = "status";
      detail.statusKey = value.substring("status:".length);
    } else {
      detail.action = value;
    }
    this.dispatchEvent(new CustomEvent("cardaction", { detail }));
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
