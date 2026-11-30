import { LightningElement, api } from "lwc";
import { labels, format } from "c/pmimpLabels";

const HEX_COLOR = /^#[0-9a-fA-F]{6}$/;

/**
 * One board column: header (label, count, workflow color), its cards and "Load more".
 * Fires `loadmore` with { statusKey, cursor }; the board fetches and appends the page.
 * As a drop zone it fires `cardmove` with { itemId, statusKey, index }, where index is the
 * place among the shown cards (the dragged card included) under the pointer. A card's
 * "Move to..." choice becomes the same `cardmove`: up / down by one, or the top of another
 * column (always a known neighbour, even when the column has more cards to load).
 */
export default class PmimpBoardColumn extends LightningElement {
  /** BoardColumnDto */
  @api column;
  /** True when the board is read-only */
  @api readOnly = false;
  /** Board columns [{ statusKey, label }] for the cards' "Move to..." menu */
  @api statuses = [];

  labels = labels;
  isDragOver = false;

  get itemsClass() {
    return this.isDragOver ? "items drag-over" : "items";
  }

  handleDragOver(event) {
    if (this.readOnly) {
      return;
    }
    event.preventDefault(); // allows the drop
    event.dataTransfer.dropEffect = "move";
    this.isDragOver = true;
  }

  handleDragLeave() {
    this.isDragOver = false;
  }

  handleDrop(event) {
    this.isDragOver = false;
    if (this.readOnly) {
      return;
    }
    event.preventDefault();
    const itemId = event.dataTransfer.getData("text/plain");
    if (!itemId) {
      return;
    }
    this.dispatchEvent(
      new CustomEvent("cardmove", {
        detail: {
          itemId,
          statusKey: this.column.statusKey,
          index: this.dropIndex(event.clientY)
        }
      })
    );
  }

  handleCardOpen(event) {
    this.dispatchEvent(
      new CustomEvent("cardopen", { detail: { ...event.detail } })
    );
  }

  handleCardAction(event) {
    const { itemId, action, statusKey } = event.detail;
    const from = this.column.items.findIndex((item) => item.id === itemId);
    let target = { statusKey: this.column.statusKey, index: from };
    if (action === "up") {
      target.index = from - 1;
    } else if (action === "down") {
      target.index = from + 2; // the card itself counts in the index
    } else if (action === "status") {
      target = { statusKey, index: 0 };
    }
    if (target.index < 0) {
      return;
    }
    this.dispatchEvent(
      new CustomEvent("cardmove", { detail: { itemId, ...target } })
    );
  }

  // First card whose middle is below the pointer; past the last card = the end.
  dropIndex(clientY) {
    const cards = [...this.template.querySelectorAll("c-pmimp-card")];
    const index = cards.findIndex((card) => {
      const box = card.getBoundingClientRect();
      return clientY < box.top + box.height / 2;
    });
    return index === -1 ? cards.length : index;
  }

  get countText() {
    return format(labels.itemCount, this.column?.totalCount ?? 0);
  }

  get isEmpty() {
    return !this.column?.items?.length;
  }

  // Only a #RRGGBB color from the workflow reaches the style attribute.
  get headerStyle() {
    const color = this.column?.color;
    return HEX_COLOR.test(color || "") ? `border-top-color: ${color};` : "";
  }

  handleLoadMore() {
    this.dispatchEvent(
      new CustomEvent("loadmore", {
        detail: {
          statusKey: this.column.statusKey,
          cursor: this.column.nextCursor
        }
      })
    );
  }
}
