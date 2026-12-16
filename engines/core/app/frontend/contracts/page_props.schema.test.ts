import { describe, expect, it } from "vitest";

import { sharedPropsSchema } from "./page_props.schema";

function props(timeZone: string) {
  return {
    auth: { viewer: null },
    trace: { requestId: "request-1", traceId: "trace-1" },
    app: {
      name: "Rafelo",
      locale: "en",
      locales: ["en", "th"],
      localeHrefs: [
        { locale: "en", href: "/en" },
        { locale: "th", href: "/th" },
      ],
      homeHref: "/en",
      signInHref: "/en/sign_in",
      timeZone,
    },
    nav: [],
    errors: {},
  };
}

describe("sharedPropsSchema timeZone", () => {
  it.each(["Asia/Bangkok", "America/Chicago", "UTC", "Etc/UTC"])("accepts %s", (value) => {
    expect(sharedPropsSchema.safeParse(props(value)).success).toBe(true);
  });

  it.each(["Bangkok", "Central Time (US & Canada)", "Mars/Olympus", ""])("refuses %s", (value) => {
    expect(sharedPropsSchema.safeParse(props(value)).success).toBe(false);
  });
});
