import "@core/contracts/page_props.schema";
import { describe, expect, it } from "vitest";
import { z } from "zod";

describe("zod config", () => {
  it("disables JIT when the contract module loads", () => {
    expect(z.config().jitless).toBe(true);
  });
});
