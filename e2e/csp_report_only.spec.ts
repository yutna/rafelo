import { expect, test, type Page } from "@playwright/test";

type Violation = { directive: string; blocked: string; disposition: string };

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
  const response = await page.goto("/en/sign_in");

  expect(response?.headers()["content-security-policy-report-only"]).toContain(
    "report-uri /core/csp_reports",
  );
  expect(response?.headers()["content-security-policy"]).toBeUndefined();
});

async function signIn(page: Page) {
  await page.goto("/en/sign_in");
  await page.getByTestId("signin.email").fill("ada@example.test");
  await page.getByTestId("signin.password").fill("secret");
  await Promise.all([page.waitForURL(/\/en\/?$/), page.getByTestId("signin.submit").click()]);
}

function cspPaths(): string[] {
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
  expect(parsed).toContain("/en");
  expect(parsed).toContain("/en/component_catalog");
  return parsed;
}

test("no signed-in page sends a CSP report and no violation fires", async ({ page }) => {
  const reports = watchCsp(page);
  if (process.env.E2E_SESSION_COOKIE) {
    await page.setExtraHTTPHeaders({ Cookie: process.env.E2E_SESSION_COOKIE });
  } else {
    await signIn(page);
  }

  for (const path of cspPaths()) {
    const response = await page.goto(path);
    expect(response?.status(), path).toBeLessThan(400);
    await expect(page.getByTestId("app.main")).toBeVisible();
    await page.waitForTimeout(500);

    expect(reports, path).toEqual([]);
    expect(await violations(page), path).toEqual([]);
  }
});

test("a deliberate inline script is reported (canary)", async ({ page }) => {
  const reports = watchCsp(page);
  await page.goto("/en/sign_in");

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
