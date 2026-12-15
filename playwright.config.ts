import { defineConfig, devices } from "@playwright/test";

import { engineE2eProjects } from "./script/ci/playwright_projects.mts";

function catalogStorageState() {
  const raw = process.env.E2E_SESSION_COOKIES;
  if (!raw) return undefined;
  let cookies: Record<string, string>;
  try {
    cookies = JSON.parse(raw) as Record<string, string>;
  } catch {
    throw new Error("E2E_SESSION_COOKIES is not valid JSON; run script/ci/e2e");
  }
  const base = process.env.PLAYWRIGHT_BASE_URL ?? "http://localhost:3000";
  const authority = base.split("://")[1] ?? base;
  const domain = authority.split("/")[0].split(":")[0];
  const secure = base.startsWith("https://");
  return {
    cookies: Object.entries(cookies).map(([name, value]) => ({
      name,
      value,
      domain,
      path: "/",
      expires: -1,
      httpOnly: true,
      secure,
      sameSite: "Lax" as const,
    })),
    origins: [],
  };
}

const storageState = catalogStorageState();

const suites = [
  { name: "app", testDir: "e2e" },
  ...engineE2eProjects().map((engine) => ({
    name: engine,
    testDir: `engines/${engine}/e2e`,
  })),
];

export default defineConfig({
  fullyParallel: false,
  retries: 0,
  reporter: "list",
  use: {
    baseURL: process.env.PLAYWRIGHT_BASE_URL ?? "http://localhost:3000",
    testIdAttribute: "data-testid",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },
  expect: {
    toHaveScreenshot: { maxDiffPixelRatio: 0.02, animations: "disabled" },
  },
  projects: suites.map((suite) => ({
    ...suite,
    use: {
      ...devices["Desktop Chrome"],
      ...(suite.name === "design_system" && storageState ? { storageState } : {}),
    },
  })),
  webServer: process.env.PLAYWRIGHT_BASE_URL
    ? undefined
    : {
        command: "CSP_REPORT_ONLY=true bin/dev",
        url: "http://localhost:3000/up",
        reuseExistingServer: !process.env.CI,
        timeout: 120_000,
      },
});
