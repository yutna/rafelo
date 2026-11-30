import { describe, expect, it } from "vitest";

import { pageSchema } from "./new.schema";

const props = {
  auth: { viewer: null },
  trace: { requestId: "request-1", traceId: "trace-1" },
  app: {
    name: "Rafelo",
    locale: "en",
    locales: ["en", "th"],
    localeHrefs: [
      { locale: "en", href: "/en/sign_in" },
      { locale: "th", href: "/th/sign_in" },
    ],
    homeHref: "/en",
    signInHref: "/en/sign_in",
    timeZone: "Asia/Bangkok",
  },
  nav: [],
  errors: {},
  data: { error: null, formHref: "/en/sign_in" },
  meta: { csrfToken: "token" },
  query: {},
  pagination: null,
  can: {},
};

describe("Sign-in page schema", () => {
  it("accepts the props the page renders", () => {
    expect(pageSchema.safeParse(props).success).toBe(true);
  });

  it("rejects a protocol-relative formHref", () => {
    const result = pageSchema.safeParse({
      ...props,
      data: { error: null, formHref: "//evil.example/sign_in" },
    });

    expect(result.success).toBe(false);
  });
});
