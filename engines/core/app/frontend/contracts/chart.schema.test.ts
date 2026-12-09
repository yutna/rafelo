import { describe, expect, it } from "vitest";

import { chartPointSchema, chartSeriesSchema } from "./page_props.schema";

describe("chartSeriesSchema", () => {
  it.each(["pie", "donut", "rose"] as const)("accepts a %s series", (type) => {
    expect(
      chartSeriesSchema.safeParse({
        name: "Orders",
        type,
        data: [{ label: "Jan", value: 1 }],
      }).success,
    ).toBe(true);
  });

  it("rejects a chart type the wrapper does not register", () => {
    expect(
      chartSeriesSchema.safeParse({
        name: "Orders",
        type: "bar",
        data: [{ label: "Jan", value: 1 }],
      }).success,
    ).toBe(false);
  });
});

describe("chartPointSchema", () => {
  it("accepts a date-only ISO date", () => {
    expect(chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01" }).success).toBe(
      true,
    );
  });

  it("rejects an ISO timestamp with an offset now that only a date is allowed", () => {
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T00:00:00Z" }).success,
    ).toBe(false);
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T07:00:00+07:00" })
        .success,
    ).toBe(false);
  });

  it("rejects a timestamp without an offset, which CT-02 does not allow", () => {
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T00:00:00" }).success,
    ).toBe(false);
  });

  it("rejects an impossible date", () => {
    expect(chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2026-02-31" }).success).toBe(
      false,
    );
  });
});
