import type { BrowserContext, Page } from "@playwright/test";

export type Violation = { directive: string; blocked: string; disposition: string };

export type PathResult = {
  finalUrl: string;
  status: number;
  mainVisible: boolean;
  reports: string[];
  violations: Violation[];
};

function appPath(...segments: string[]): string {
  return [ "", ...segments ].join("/");
}

/** The configured default locale's segment, never listed in this component (EP2). */
export function defaultLocale(): string {
  const locale = process.env.E2E_DEFAULT_LOCALE;
  if (!locale) throw new Error("E2E_DEFAULT_LOCALE is missing; run script/ci/e2e");
  return locale;
}

/** The smoke's path list from the Rails runner; validates it before any page (ES3). */
export function cspPaths(): string[] {
  const raw = process.env.E2E_CSP_PATHS;
  if (!raw) throw new Error("E2E_CSP_PATHS is missing; run script/ci/e2e");
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new Error("E2E_CSP_PATHS is not valid JSON");
  }
  if (
    !Array.isArray(parsed) ||
    parsed.length === 0 ||
    parsed.some((path) => typeof path !== "string" || path.length === 0)
  ) {
    throw new Error("E2E_CSP_PATHS must be a non-empty JSON string array");
  }
  const locale = defaultLocale();
  if (!parsed.includes(appPath(locale)) || !parsed.includes(appPath(locale, "component_catalog"))) {
    throw new Error("E2E_CSP_PATHS must hold the default locale's home page and component catalog");
  }
  return parsed;
}

/** Session cookies for browserContext.addCookies; never an extra Cookie header (ES1). */
export function sessionCookies(
  raw = process.env.E2E_SESSION_COOKIES,
): Array<{ name: string; value: string }> {
  if (!raw) return [];
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new Error("E2E_SESSION_COOKIES is not valid JSON");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new Error("E2E_SESSION_COOKIES must be a JSON object");
  }
  return Object.entries(parsed as Record<string, unknown>).map(([name, value]) => {
    if (typeof value !== "string" || value.length === 0) {
      throw new Error(`E2E_SESSION_COOKIES has an invalid value for ${name}`);
    }
    return { name, value };
  });
}

export async function authenticate(
  context: BrowserContext,
  page: Page,
  baseURL: string,
  signIn: (page: Page) => Promise<void>,
): Promise<void> {
  const cookies = sessionCookies();
  if (cookies.length === 0) {
    await signIn(page);
    return;
  }
  await context.addCookies(cookies.map(({ name, value }) => ({ name, value, url: baseURL })));
}

/** The failure message for one visited path, or null when it passed (ES2). */
export function smokeFailure(
  path: string,
  result: PathResult,
  locale = defaultLocale(),
): string | null {
  const finalPath = new URL(result.finalUrl).pathname;
  const signInPath = appPath(locale, "sign_in");
  if (finalPath === signInPath || finalPath === `${signInPath}/`) {
    return `${path}: ended on the sign-in page (${result.finalUrl})`;
  }
  if (result.status >= 400) return `${path}: status ${result.status}`;
  if (!result.mainVisible) return `${path}: app.main is not visible`;
  if (result.reports.length > 0) return `${path}: a request reached /core/csp_reports`;
  if (result.violations.length > 0) return `${path}: a securitypolicyviolation event fired`;
  return null;
}

export function assertSmokeResult(
  path: string,
  result: PathResult,
  locale = defaultLocale(),
): void {
  const failure = smokeFailure(path, result, locale);
  if (failure) throw new Error(failure);
}
