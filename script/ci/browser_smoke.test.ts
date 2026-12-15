import {
  assertSmokeResult,
  authenticate,
  cspPaths,
  defaultLocale,
  sessionCookies,
  smokeFailure,
  type PathResult,
} from "@core/public/browser_smoke";
import { afterEach, beforeEach, describe, expect, it } from "vitest";

const savedEnv = { ...process.env };

function validResult(overrides: Partial<PathResult> = {}): PathResult {
  return {
    finalUrl: "http://localhost:3100/th/component_catalog",
    status: 200,
    mainVisible: true,
    reports: [],
    violations: [],
    ...overrides,
  };
}

describe("browser smoke", () => {
  beforeEach(() => {
    process.env.E2E_DEFAULT_LOCALE = "th";
    process.env.E2E_CSP_PATHS = JSON.stringify(["/th", "/th/component_catalog"]);
    delete process.env.E2E_SESSION_COOKIES;
  });

  afterEach(() => {
    process.env = { ...savedEnv };
  });

  it("uses the configured default locale and validates the list before any page (EP2, ES3)", () => {
    expect(defaultLocale()).toBe("th");
    expect(cspPaths()).toEqual(["/th", "/th/component_catalog"]);

    delete process.env.E2E_CSP_PATHS;
    expect(() => cspPaths()).toThrow("E2E_CSP_PATHS is missing");
    process.env.E2E_CSP_PATHS = "not json";
    expect(() => cspPaths()).toThrow("not valid JSON");
    process.env.E2E_CSP_PATHS = "[]";
    expect(() => cspPaths()).toThrow("non-empty JSON string array");
    process.env.E2E_CSP_PATHS = JSON.stringify(["/th"]);
    expect(() => cspPaths()).toThrow("home page and component catalog");
    process.env.E2E_CSP_PATHS = JSON.stringify(["/th", "/th/component_catalog", 3]);
    expect(() => cspPaths()).toThrow("non-empty JSON string array");
    process.env.E2E_CSP_PATHS = JSON.stringify(["/th", "/th/component_catalog", ""]);
    expect(() => cspPaths()).toThrow("non-empty JSON string array");
  });

  it("adds the session cookie to the browser context (ES1)", async () => {
    process.env.E2E_SESSION_COOKIES = '{"session_token":"abc"}';
    const added: unknown[] = [];
    const context = {
      addCookies: async (cookies: unknown[]) => {
        added.push(...cookies);
      },
    };
    const page = {};
    const signIn = async () => {
      throw new Error("should not sign in when a cookie is set");
    };

    await authenticate(
      context as unknown as import("@playwright/test").BrowserContext,
      page as unknown as import("@playwright/test").Page,
      "http://localhost:3100",
      signIn,
    );

    expect(added).toEqual([{ name: "session_token", value: "abc", url: "http://localhost:3100" }]);
  });

  it("builds session cookies for the browser context (ES1)", () => {
    expect(sessionCookies()).toEqual([]);
    expect(sessionCookies('{"session_token":"abc"}')).toEqual([
      { name: "session_token", value: "abc" },
    ]);
    expect(() => sessionCookies("[]")).toThrow("JSON object");
    expect(() => sessionCookies('{"session_token":""}')).toThrow("invalid value");
  });

  it("fails a path that lands on the sign-in page, errors, loses app.main, or reports CSP (ES2)", () => {
    expect(smokeFailure("/th/x", validResult(), "th")).toBeNull();

    const signedOut = smokeFailure(
      "/th/billing/invoices",
      validResult({ finalUrl: "http://localhost:3100/th/sign_in" }),
      "th",
    );
    expect(signedOut).toContain("/th/billing/invoices");
    expect(signedOut).toContain("sign-in");

    expect(smokeFailure("/th/x", validResult({ status: 500 }), "th")).toContain("status 500");
    expect(smokeFailure("/th/x", validResult({ mainVisible: false }), "th")).toContain("app.main");
    expect(
      smokeFailure(
        "/th/x",
        validResult({ reports: ["http://localhost:3100/core/csp_reports"] }),
        "th",
      ),
    ).toContain("/core/csp_reports");
    expect(
      smokeFailure(
        "/th/x",
        validResult({
          violations: [{ directive: "script-src", blocked: "inline", disposition: "report" }],
        }),
        "th",
      ),
    ).toContain("securitypolicyviolation");
    expect(() =>
      assertSmokeResult(
        "/th/x",
        validResult({ finalUrl: "http://localhost:3100/th/sign_in" }),
        "th",
      ),
    ).toThrow(Error);
  });

  it("allows a redirect that lands on another checked page (ES2)", () => {
    const result = validResult({ finalUrl: "http://localhost:3100/th/other" });
    expect(assertSmokeResult("/th/start", result, "th")).toBeUndefined();
  });
});
