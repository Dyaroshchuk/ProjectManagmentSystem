import { LightningElement, api } from "lwc";
import {
  registerRefreshHandler,
  unregisterRefreshHandler
} from "lightning/refresh";
import getItemActivity from "@salesforce/apex/ActivityController.getItemActivity";
import { labels, format } from "c/pmimpLabels";
import { reduceError } from "c/pmimpErrors";

const PAGE_SIZE = 50;
const ICONS = {
  Created: "utility:add",
  Updated: "utility:edit",
  Status_Changed: "utility:forward",
  Moved: "utility:sort",
  Assigned: "utility:user",
  Archived: "utility:archive",
  Restored: "utility:undo"
};

/**
 * One timeline line: "<actor> <what happened>", and for a field change the old and new
 * values.
 * @param {object} entry ActivityDto
 * @returns {object} view model
 */
export function describe(entry) {
  const actor = entry.actorName || labels.timelineSomeone;
  let text;
  let showChange = false;
  switch (entry.action) {
    case "Created":
      text = labels.activityCreated;
      break;
    case "Status_Changed":
      text = format(
        labels.activityStatusChanged,
        entry.oldValue || labels.timelineEmptyValue,
        entry.newValue || labels.timelineEmptyValue
      );
      break;
    case "Moved":
      text = labels.activityMoved;
      break;
    case "Assigned":
      text = entry.newValue
        ? format(labels.activityAssigned, entry.newValue)
        : labels.activityUnassigned;
      break;
    case "Archived":
      text = labels.activityArchived;
      break;
    case "Restored":
      text = labels.activityRestored;
      break;
    default:
      text = format(
        labels.activityUpdated,
        entry.fieldLabel || entry.fieldName
      );
      showChange = true;
  }
  return {
    id: entry.id,
    actor,
    text,
    showChange,
    isDatetime: entry.valueType === "datetime",
    oldValue: entry.oldValue,
    newValue: entry.newValue,
    oldText: entry.oldValue || labels.timelineEmptyValue,
    newText: entry.newValue || labels.timelineEmptyValue,
    occurredAt: entry.occurredAt,
    icon: ICONS[entry.action] || "utility:edit"
  };
}

/**
 * History of a work item on its record page, newest first, with "Show more". Reloads on
 * the page's Lightning refresh.
 */
export default class PmimpActivityTimeline extends LightningElement {
  /** Work_Item__c record ID (from the record page) */
  @api recordId;

  labels = labels;
  entries = [];
  hasMore = false;
  nextOffset = 0;
  isLoading = false;
  errorMessage;
  refreshHandlerId;

  connectedCallback() {
    this.refreshHandlerId = registerRefreshHandler(this, this.refresh);
    this.load(true);
  }

  disconnectedCallback() {
    unregisterRefreshHandler(this.refreshHandlerId);
  }

  get isEmpty() {
    return !this.isLoading && !this.errorMessage && this.entries.length === 0;
  }

  /** Reloads the newest page. */
  @api
  refresh() {
    return this.load(true);
  }

  handleShowMore() {
    this.load(false);
  }

  handleRefresh() {
    this.load(true);
  }

  async load(fromStart) {
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      const page = await getItemActivity({
        workItemId: this.recordId,
        pageSize: PAGE_SIZE,
        offset: fromStart ? 0 : this.nextOffset
      });
      const entries = page.entries.map(describe);
      this.entries = fromStart ? entries : [...this.entries, ...entries];
      this.hasMore = page.hasMore;
      this.nextOffset = page.nextOffset || 0;
    } catch (error) {
      this.errorMessage = reduceError(error).message;
    } finally {
      this.isLoading = false;
    }
  }
}
