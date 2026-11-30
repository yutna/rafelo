import { describe, expect, it } from "vitest";

import { chartPointSchema } from "./page_props.schema";

describe("chartPointSchema", () => {
  it("accepts a date-only ISO date", () => {
    expect(chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01" }).success).toBe(
      true,
    );
  });

  it("accepts an ISO timestamp with an offset during the additive release", () => {
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T00:00:00Z" }).success,
    ).toBe(true);
    expect(
      chartPointSchema.safeParse({ label: "Jan", value: 1, date: "2027-01-01T07:00:00+07:00" })
        .success,
    ).toBe(true);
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
