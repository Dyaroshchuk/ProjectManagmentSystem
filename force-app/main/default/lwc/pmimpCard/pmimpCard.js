import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { labels } from "c/pmimpLabels";

/**
 * One card on the board: key, title, priority, assignee, due date, and for a subtask the
 * Subtask badge with its parent's key and title. Clicking the key opens the item.
 */
export default class PmimpCard extends NavigationMixin(LightningElement) {
  /** WorkItemDto */
  @api item;

  labels = labels;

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
