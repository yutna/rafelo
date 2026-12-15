import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

// A fixed viewport keeps the two screenshots independent of font-metric
// rounding in the bottom whitespace; the catalog still fits in one frame.
const CATALOG_VIEWPORT = { width: 1280, height: 1750 };
const LOCALE = process.env.E2E_DEFAULT_LOCALE;
if (!LOCALE) throw new Error("E2E_DEFAULT_LOCALE is missing; run script/ci/e2e");
test.use({ viewport: CATALOG_VIEWPORT });

async function expectCatalogFits(page: import("@playwright/test").Page) {
  const { bottom, width } = await page.getByTestId("app.main").evaluate((main) => ({
    bottom: main.firstElementChild?.getBoundingClientRect().bottom ?? 0,
    width: document.documentElement.scrollWidth,
  }));
  expect(bottom).toBeLessThanOrEqual(CATALOG_VIEWPORT.height);
  expect(width).toBeLessThanOrEqual(CATALOG_VIEWPORT.width);
}

test("catalog has no serious axe violations", async ({ page }) => {
  await page.goto(`/${LOCALE}/component_catalog`);
  const results = await new AxeBuilder({ page })
    .withTags(["wcag2a", "wcag2aa", "wcag21aa", "wcag22aa"])
    .analyze();

  expect(
    results.violations.filter(
      (violation) => violation.impact === "serious" || violation.impact === "critical",
    ),
  ).toEqual([]);
});

test("catalog chart reads every theme token from the real stylesheet", async ({ page }) => {
  await page.goto(`/${LOCALE}/component_catalog`);
  const chart = page.getByTestId("catalog-chart");
  await expect(chart).toBeVisible();

  const values = await chart.evaluate((element) =>
    [
      "--color-primary",
      "--color-primary-hover",
      "--color-danger",
      "--color-success",
      "--color-muted-foreground",
      "--color-surface",
    ].map((token) => getComputedStyle(element).getPropertyValue(token).trim()),
  );

  for (const value of values) expect(value).not.toBe("");
});

test("catalog screenshot matches its committed baseline", async ({ page }) => {
  await page.goto(`/${LOCALE}/component_catalog`);
  await expect(page.getByTestId("catalog-button")).toBeVisible();
  await expect(page.getByTestId("catalog-download")).toHaveAttribute("href", "/icon.svg");
  await expect(page.getByTestId("catalog-download")).toHaveAttribute("download", "icon.svg");
  await expect(page.getByTestId("catalog-chart")).toBeVisible();
  await expect(page.getByTestId("catalog-empty")).toBeVisible();
  await expectCatalogFits(page);
  await expect(page).toHaveScreenshot("catalog.png", { fullPage: false, animations: "disabled" });
});

test("Thai catalog shows the Buddhist calendar", async ({ page }) => {
  await page.goto("/th/component_catalog");
  await expect(page.getByTestId("app-root")).toHaveAttribute("lang", "th");
  const chart = page.getByTestId("catalog-chart");
  await expect(chart).toBeVisible();
  await expect(chart).toHaveAttribute("role", "img");
  await expect(chart).toHaveAttribute("aria-label", "แผนภูมิตัวอย่าง");
  await expect(chart).not.toHaveAttribute("aria-hidden");
  await expect(page.getByTestId("catalog-empty")).toBeVisible();
  await expectCatalogFits(page);
  await expect(page).toHaveScreenshot("catalog-th.png", {
    fullPage: false,
    animations: "disabled",
  });
});
