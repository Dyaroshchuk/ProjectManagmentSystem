/**
 * Jest mock of lightning/navigation that records the last navigation, so tests can
 * assert where a component navigated (getNavigateCalledWith).
 */
import { createTestWireAdapter } from "@salesforce/sfdx-lwc-jest";

export const CurrentPageReference = createTestWireAdapter(jest.fn());

const Navigate = Symbol("Navigate");
const GenerateUrl = Symbol("GenerateUrl");
let lastPageReference;
let lastReplace;

export const NavigationMixin = (Base) =>
  class extends Base {
    [Navigate](pageReference, replace) {
      lastPageReference = pageReference;
      lastReplace = replace;
    }

    [GenerateUrl](pageReference) {
      lastPageReference = pageReference;
      return Promise.resolve("https://example.com");
    }
  };
NavigationMixin.Navigate = Navigate;
NavigationMixin.GenerateUrl = GenerateUrl;

export const getNavigateCalledWith = () => ({
  pageReference: lastPageReference,
  replace: lastReplace
});
