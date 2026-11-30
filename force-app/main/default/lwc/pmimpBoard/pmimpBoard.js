import { LightningElement, api, wire } from "lwc";
import { refreshApex } from "@salesforce/apex";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import {
  registerRefreshHandler,
  unregisterRefreshHandler
} from "lightning/refresh";
import getBoard from "@salesforce/apex/BoardController.getBoard";
import loadMore from "@salesforce/apex/BoardController.loadMore";
import moveItem from "@salesforce/apex/WorkItemController.moveItem";
import LightningConfirm from "lightning/confirm";
import PmimpItemModal from "c/pmimpItemModal";
import { labels } from "c/pmimpLabels";
import { reduceError } from "c/pmimpErrors";
import { planMove, replaceItem, replaceColumnItems } from "c/pmimpBoardMoves";

const PAGE_SIZE = 50;

/**
 * The Kanban board on the Project record page. Owns the board state: the wired board is
 * copied into `columns` (wired data is frozen), "load more" pages are appended to it, and a
 * dropped card moves at once (optimistic) while the server saves it: on failure the board
 * rolls back and says why; on CONFLICT the affected columns reload; on
 * CONFIRMATION_REQUIRED (a DONE parent would reopen) the user is asked first.
 */
export default class PmimpBoard extends LightningElement {
  /** Project__c record ID (from the record page) */
  @api recordId;

  labels = labels;
  columns = [];
  /** BoardFilters sent to the server; null = no filter */
  filters = null;
  /** Assignee choices [{ label, value }], taken from the unfiltered board */
  assignees = [];
  readOnly = false;
  error;
  isLoading = true;
  wiredBoard;

  refreshHandlerId;

  // A RefreshEvent on the page (e.g. the workflow editor saved) reloads the board.
  connectedCallback() {
    this.refreshHandlerId = registerRefreshHandler(this, this.refresh);
  }

  disconnectedCallback() {
    unregisterRefreshHandler(this.refreshHandlerId);
  }

  @wire(getBoard, {
    projectId: "$recordId",
    filters: "$filters",
    pageSize: PAGE_SIZE
  })
  receiveBoard(result) {
    this.wiredBoard = result;
    const { data, error } = result;
    if (data) {
      this.columns = data.columns.map((column) => ({
        ...column,
        items: [...column.items]
      }));
      this.readOnly = data.readOnly;
      if (!this.filters) {
        this.assignees = assigneesOf(this.columns);
      }
      this.error = undefined;
      this.isLoading = false;
    } else if (error) {
      this.error = reduceError(error);
      this.columns = [];
      this.isLoading = false;
    }
  }

  get canCreate() {
    return this.showBoard && !this.readOnly;
  }

  get statuses() {
    return this.columns.map(({ statusKey, label }) => ({ statusKey, label }));
  }

  handleNewItem() {
    this.openItem(null);
  }

  handleCardOpen(event) {
    this.openItem(event.detail.itemId);
  }

  // Opens the item modal; a save or archive reloads the board.
  async openItem(itemId) {
    const result = await PmimpItemModal.open({
      size: "small",
      projectId: this.recordId,
      itemId,
      statuses: this.statuses,
      readOnly: this.readOnly
    });
    if (result?.saved || result?.archived) {
      await this.refresh();
    }
  }

  handleFilterChange(event) {
    const { assigneeId, mineOnly } = event.detail;
    this.filters = assigneeId || mineOnly ? { assigneeId, mineOnly } : null;
    this.isLoading = true;
  }

  get showBoard() {
    return !this.isLoading && !this.error;
  }

  /** Reloads the whole board from the server. */
  @api
  async refresh() {
    this.isLoading = true;
    try {
      await refreshApex(this.wiredBoard);
    } finally {
      this.isLoading = false;
    }
  }

  handleRetry() {
    this.error = undefined;
    this.refresh();
  }

  async handleCardMove(event) {
    const { itemId, statusKey, index } = event.detail;
    const plan = planMove(this.columns, itemId, statusKey, index);
    if (!plan) {
      return;
    }
    const before = this.columns;
    this.columns = plan.columns;
    await this.saveMove(plan, before, false);
  }

  async saveMove(plan, before, confirmParentReopen) {
    try {
      const saved = await moveItem({
        request: {
          itemId: plan.item.id,
          statusKey: plan.statusKey,
          afterItemId: plan.afterId,
          beforeItemId: plan.beforeId,
          lastModifiedAt: plan.item.lastModifiedAt,
          confirmParentReopen
        }
      });
      this.columns = replaceItem(this.columns, saved);
    } catch (error) {
      const reason = reduceError(error);
      if (reason.code === "CONFIRMATION_REQUIRED" && !confirmParentReopen) {
        const confirmed = await LightningConfirm.open({
          label: labels.reopenTitle,
          message: reason.message,
          theme: "warning"
        });
        if (confirmed) {
          await this.saveMove(plan, before, true);
          return;
        }
        this.columns = before;
        return;
      }
      this.columns = before;
      this.showError(labels.moveFailed, reason.message);
      if (reason.code === "CONFLICT") {
        await this.reloadColumns([plan.fromStatusKey, plan.statusKey]);
      }
    }
  }

  // Replaces the shown items of these columns with a fresh first page (in parallel).
  async reloadColumns(statusKeys) {
    const pages = await Promise.all(
      [...new Set(statusKeys)].map((statusKey) => this.loadFirstPage(statusKey))
    );
    pages
      .filter((page) => page)
      .forEach(({ statusKey, page }) => {
        this.columns = replaceColumnItems(this.columns, statusKey, page);
      });
  }

  async loadFirstPage(statusKey) {
    const shown =
      this.columns.find((column) => column.statusKey === statusKey)?.items
        .length ?? 0;
    try {
      const page = await loadMore({
        request: {
          projectId: this.recordId,
          statusKey,
          filters: this.filters,
          cursor: null,
          pageSize: Math.max(shown, PAGE_SIZE)
        }
      });
      return { statusKey, page };
    } catch (error) {
      this.showError(labels.errorTitle, reduceError(error).message);
      return null;
    }
  }

  showError(title, message) {
    this.dispatchEvent(
      new ShowToastEvent({ title, message, variant: "error" })
    );
  }

  async handleLoadMore(event) {
    const { statusKey, cursor } = event.detail;
    try {
      const page = await loadMore({
        request: {
          projectId: this.recordId,
          statusKey,
          filters: this.filters,
          cursor,
          pageSize: PAGE_SIZE
        }
      });
      this.columns = this.columns.map((column) => {
        if (column.statusKey !== statusKey) {
          return column;
        }
        return {
          ...column,
          items: [...column.items, ...page.items],
          hasMore: page.hasMore,
          nextCursor: page.nextCursor
        };
      });
    } catch (error) {
      this.showError(labels.errorTitle, reduceError(error).message);
    }
  }
}

// Distinct assignees on the board, by name.
function assigneesOf(columns) {
  const byId = new Map();
  columns.forEach((column) =>
    column.items
      .filter((item) => item.assigneeId)
      .forEach((item) => byId.set(item.assigneeId, item.assigneeName))
  );
  return [...byId.entries()]
    .map(([value, label]) => ({ value, label }))
    .sort((a, b) => a.label.localeCompare(b.label));
}
