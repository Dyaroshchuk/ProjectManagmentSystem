import { LightningElement, api } from "lwc";
import { labels } from "c/pmimpLabels";

/**
 * Board filters: one assignee, or the caller's own items. Fires `filterchange` with
 * { assigneeId, mineOnly } (null / false when not filtering).
 */
export default class PmimpBoardFilters extends LightningElement {
  /** Assignees to choose from: [{ label, value }] */
  @api assignees = [];

  labels = labels;
  assigneeId = "";
  mineOnly = false;

  get assigneeOptions() {
    return [{ label: labels.filterAllAssignees, value: "" }, ...this.assignees];
  }

  // "My items" already says who: the assignee picker is off while it is on.
  get assigneeDisabled() {
    return this.mineOnly;
  }

  handleAssigneeChange(event) {
    this.assigneeId = event.detail.value;
    this.notify();
  }

  handleMineChange(event) {
    this.mineOnly = event.target.checked;
    this.notify();
  }

  notify() {
    this.dispatchEvent(
      new CustomEvent("filterchange", {
        detail: {
          assigneeId: this.mineOnly ? null : this.assigneeId || null,
          mineOnly: this.mineOnly
        }
      })
    );
  }
}
