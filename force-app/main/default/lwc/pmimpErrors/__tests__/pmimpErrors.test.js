import { reduceError } from "c/pmimpErrors";
import { format } from "c/pmimpLabels";

describe("c-pmimp-errors reduceError", () => {
  it("reads the ErrorDto JSON of an AuraHandledException", () => {
    const error = {
      body: {
        message: JSON.stringify({
          code: "CONFLICT",
          message: "Reload the column.",
          fields: ["position"],
          details: { itemId: "a03" }
        })
      }
    };
    expect(reduceError(error)).toEqual({
      code: "CONFLICT",
      message: "Reload the column.",
      fields: ["position"],
      details: { itemId: "a03" }
    });
  });

  it("fills missing ErrorDto parts", () => {
    const result = reduceError({
      body: { message: JSON.stringify({ code: "VALIDATION" }) }
    });
    expect(result.code).toBe("VALIDATION");
    expect(result.message).toBe("c.PMIMP_Error_Unexpected");
    expect(result.fields).toEqual([]);
    expect(result.details).toEqual({});
  });

  it("keeps a plain message as an internal error", () => {
    expect(
      reduceError({ body: { message: "Script-thrown exception" } })
    ).toEqual({
      code: "INTERNAL_ERROR",
      message: "Script-thrown exception",
      fields: [],
      details: {}
    });
    expect(reduceError(new Error("network down")).message).toBe("network down");
  });

  it("falls back to the generic label", () => {
    expect(reduceError(undefined).message).toBe("c.PMIMP_Error_Unexpected");
    expect(reduceError({ body: {} }).code).toBe("INTERNAL_ERROR");
    expect(reduceError({ body: { message: "" } }).message).toBe(
      "c.PMIMP_Error_Unexpected"
    );
  });
});

describe("c-pmimp-labels format", () => {
  it("fills placeholders and leaves unknown ones", () => {
    expect(format("{0} of {1}", 3, 7)).toBe("3 of 7");
    expect(format("{0} items {2}", 0)).toBe("0 items {2}");
  });
});
