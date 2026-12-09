import { describe, expect, it } from "vitest";

import { localeHomeHref } from "./home_href";

const shared = {
  auth: { viewer: null },
  trace: { requestId: "request-1", traceId: "trace-1" },
  app: {
    name: "Rafelo",
    locale: "th",
    locales: ["en", "th"],
    // The locale switcher's hrefs point at the current page, not the home page.
    localeHrefs: [
      { locale: "en", href: "/en/orders/1" },
      { locale: "th", href: "/th/orders/1" },
    ],
    homeHref: "/th",
    signInHref: "/th/sign_in",
    timeZone: "Asia/Bangkok",
  },
  nav: [],
  errors: {},
};

describe("localeHomeHref", () => {
  it("picks the Rails-built home href for the current locale", () => {
    expect(localeHomeHref(shared)).toBe("/th");
  });

  it("does not use the locale switcher's current-page href", () => {
    expect(localeHomeHref(shared)).not.toBe("/th/orders/1");
  });

  it("keeps the locale home when another shared prop is malformed", () => {
    expect(localeHomeHref({ app: shared.app, nav: "broken", trace: null })).toBe("/th");
  });

  it("keeps the locale home when a sibling app field is malformed", () => {
    const app = {
      ...shared.app,
      localeHrefs: [{ locale: "en", href: "https://evil.test" }],
      signInHref: "javascript:alert(1)",
    };

    expect(localeHomeHref({ app })).toBe("/th");
  });

  it("falls back to / when homeHref itself is malformed", () => {
    expect(localeHomeHref({ app: { ...shared.app, homeHref: "https://evil.test" } })).toBe("/");
    expect(localeHomeHref({ app: { ...shared.app, homeHref: undefined } })).toBe("/");
  });

  it("falls back to / when the props are not shared props", () => {
    expect(localeHomeHref({})).toBe("/");
    expect(localeHomeHref(undefined)).toBe("/");
  });
});
