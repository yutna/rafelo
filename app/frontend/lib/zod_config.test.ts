import "./zod_config";

import { describe, expect, it } from "vitest";
import { z } from "zod";

describe("zod config", () => {
  it("disables JIT so the strict CSP never sees an eval probe", () => {
    expect(z.config().jitless).toBe(true);
  });
});
