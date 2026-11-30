import { LightningElement, api, wire } from "lwc";
import { refreshApex } from "@salesforce/apex";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getBoard from "@salesforce/apex/BoardController.getBoard";
import loadMore from "@salesforce/apex/BoardController.loadMore";
import { labels } from "c/pmimpLabels";
import { reduceError } from "c/pmimpErrors";

const PAGE_SIZE = 50;

/**
 * The Kanban board on the Project record page. Owns the board state: the wired board is
 * copied into `columns` (wired data is frozen), "load more" pages are appended to it, and
 * drag and drop (task 3.4) will update it optimistically.
 */
export default class PmimpBoard extends LightningElement {
  /** Project__c record ID (from the record page) */
  @api recordId;

  labels = labels;
  columns = [];
  readOnly = false;
  error;
  isLoading = true;
  wiredBoard;

  @wire(getBoard, {
    projectId: "$recordId",
    filters: null,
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
      this.error = undefined;
      this.isLoading = false;
    } else if (error) {
      this.error = reduceError(error);
      this.columns = [];
      this.isLoading = false;
    }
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

  async handleLoadMore(event) {
    const { statusKey, cursor } = event.detail;
    try {
      const page = await loadMore({
        request: {
          projectId: this.recordId,
          statusKey,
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
      this.dispatchEvent(
        new ShowToastEvent({
          title: labels.errorTitle,
          message: reduceError(error).message,
          variant: "error"
        })
      );
    }
  }
}
