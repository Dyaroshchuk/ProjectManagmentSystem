/**
 * Reads the PMIMP error contract: Apex controllers throw an AuraHandledException whose
 * message is the ErrorDto JSON ({ code, message, fields, details }).
 */
import { labels } from "c/pmimpLabels";

/**
 * The error code and message of a failed Apex call (or any error).
 * @param {*} error error from a wire or an imperative Apex call
 * @returns {{code: string, message: string, fields: string[], details: object}} error
 */
export function reduceError(error) {
  const raw = error?.body?.message ?? error?.message;
  if (typeof raw === "string") {
    try {
      const dto = JSON.parse(raw);
      if (dto && typeof dto.code === "string") {
        return {
          code: dto.code,
          message: dto.message || labels.unexpectedError,
          fields: dto.fields || [],
          details: dto.details || {}
        };
      }
    } catch {
      // not the ErrorDto JSON: use the text as it is
    }
    if (raw) {
      return { code: "INTERNAL_ERROR", message: raw, fields: [], details: {} };
    }
  }
  return {
    code: "INTERNAL_ERROR",
    message: labels.unexpectedError,
    fields: [],
    details: {}
  };
}
