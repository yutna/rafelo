import {
  assertSmokeResult,
  authenticate,
  cspPaths,
  defaultLocale,
  type Violation,
} from "@core/public/browser_smoke";
import { expect, test, type Page } from "@playwright/test";

const SMOKE_PATHS = cspPaths();
const LOCALE = defaultLocale();

function watchCsp(page: Page) {
  const reports: string[] = [];
  page.on("request", (request) => {
    if (new URL(request.url()).pathname === "/core/csp_reports") reports.push(request.url());
  });
  page.addInitScript(() => {
    (window as unknown as { __cspViolations: Violation[] }).__cspViolations = [];
    document.addEventListener("securitypolicyviolation", (event) => {
      (window as unknown as { __cspViolations: Violation[] }).__cspViolations.push({
        directive: event.effectiveDirective,
        blocked: event.blockedURI,
        disposition: event.disposition,
      });
    });
  });
  return reports;
}

async function violations(page: Page): Promise<Violation[]> {
  return page.evaluate(
    () => (window as unknown as { __cspViolations: Violation[] }).__cspViolations ?? [],
  );
}

test("the smoke server runs under CSP Report-Only", async ({ page }) => {
  const response = await page.goto(`/${LOCALE}/sign_in`);

  expect(response?.headers()["content-security-policy-report-only"]).toContain(
    "report-uri /core/csp_reports",
  );
  expect(response?.headers()["content-security-policy"]).toBeUndefined();
});

async function signIn(page: Page) {
  await page.goto(`/${LOCALE}/sign_in`);
  await page.getByTestId("signin.email").fill("ada@example.test");
  await page.getByTestId("signin.password").fill("secret");
  await Promise.all([
    page.waitForURL((url) => url.pathname === `/${LOCALE}` || url.pathname === `/${LOCALE}/`),
    page.getByTestId("signin.submit").click(),
  ]);
}

test("no signed-in page sends a CSP report and no violation fires", async ({
  page,
  context,
}, testInfo) => {
  const reports = watchCsp(page);
  const baseURL = testInfo.project.use.baseURL;
  if (!baseURL) throw new Error("PLAYWRIGHT_BASE_URL is missing; run script/ci/e2e");
  await authenticate(context, page, baseURL, signIn);

  for (const path of SMOKE_PATHS) {
    reports.length = 0;
    const response = await page.goto(path);
    await page.waitForTimeout(500);
    assertSmokeResult(path, {
      finalUrl: page.url(),
      status: response?.status() ?? 0,
      mainVisible: await page.getByTestId("app.main").isVisible(),
      reports: [...reports],
      violations: await violations(page),
    });
  }
});

test("a deliberate inline script is reported (canary)", async ({ page }) => {
  const reports = watchCsp(page);
  await page.goto(`/${LOCALE}/sign_in`);

  const response = page.waitForResponse(
    (candidate) => new URL(candidate.url()).pathname === "/core/csp_reports",
  );
  await page.evaluate(() => {
    const script = document.createElement("script");
    script.textContent = "window.__csp_canary = true";
    document.head.appendChild(script);
  });

  await response;
  await expect
    .poll(async () => (await violations(page)).length, { timeout: 5_000 })
    .toBeGreaterThan(0);
  expect(reports.length).toBeGreaterThan(0);
});
