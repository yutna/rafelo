import { describe, expect, it } from "vitest";

import { dataTableFeatures } from "./data_table.features";
import { dataTableFeatures as additivelyExported } from "./data_table.types";

describe("dataTableFeatures", () => {
  it("stays importable from the old types module for one release", () => {
    expect(additivelyExported).toBe(dataTableFeatures);
    expect(additivelyExported.rowSortingFeature).toBeDefined();
  });
});
