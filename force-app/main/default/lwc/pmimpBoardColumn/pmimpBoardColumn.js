import { LightningElement, api } from "lwc";
import { labels, format } from "c/pmimpLabels";

const HEX_COLOR = /^#[0-9a-fA-F]{6}$/;

/**
 * One board column: header (label, count, workflow color), its cards and "Load more".
 * Fires `loadmore` with { statusKey, cursor }; the board fetches and appends the page.
 */
export default class PmimpBoardColumn extends LightningElement {
  /** BoardColumnDto */
  @api column;
  /** True when the board is read-only */
  @api readOnly = false;

  labels = labels;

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
