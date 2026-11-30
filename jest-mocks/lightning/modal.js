/**
 * Jest mock of lightning/modal (sfdx-lwc-jest has none): a LightningElement with the
 * modal's public API. Tests spy on LightningModal.open in components that open a modal,
 * and listen for "close" on a rendered modal.
 */
import { LightningElement, api } from "lwc";

export default class LightningModal extends LightningElement {
  @api size;
  @api label;
  @api description;
  @api disableClose;

  static open() {
    return Promise.resolve();
  }

  close(result) {
    this.dispatchEvent(new CustomEvent("close", { detail: result }));
  }
}
