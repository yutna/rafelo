import { describe, expect, it } from "vitest";

import { chartPointSchema } from "./page_props.schema";

describe("chartPointSchema", () => {
  it("accepts a date-only ISO date", () => {
    expect(chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01" }).success).toBe(
      true,
    );
  });

  it("rejects a date-time, which is not a calendar date", () => {
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T00:00:00Z" }).success,
    ).toBe(false);
  });

  it("rejects an impossible date", () => {
    expect(chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2026-02-31" }).success).toBe(
      false,
    );
  });
});
