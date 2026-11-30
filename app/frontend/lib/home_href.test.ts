import { describe, expect, it } from "vitest";

import { localeHomeHref } from "./home_href";

const shared = {
  auth: { viewer: null },
  trace: { requestId: "request-1", traceId: "trace-1" },
  app: {
    name: "Rafelo",
    locale: "th",
    locales: ["en", "th"],
    localeHrefs: [
      { locale: "en", href: "/en" },
      { locale: "th", href: "/th" },
    ],
    signInHref: "/th/sign_in",
    timeZone: "Asia/Bangkok",
  },
  nav: [],
  errors: {},
};

describe("localeHomeHref", () => {
  it("picks the Rails-built href for the current locale", () => {
    expect(localeHomeHref(shared)).toBe("/th");
  });

  it("falls back to the sign-in href when the locale has no entry", () => {
    expect(localeHomeHref({ ...shared, app: { ...shared.app, localeHrefs: [] } })).toBe(
      "/th/sign_in",
    );
  });

  it("falls back to / when the props are not shared props", () => {
    expect(localeHomeHref({})).toBe("/");
    expect(localeHomeHref(undefined)).toBe("/");
  });
});
