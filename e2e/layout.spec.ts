import { defaultLocale } from "@core/public/browser_smoke";
import { expect, test, type Page } from "@playwright/test";

const LOCALE = defaultLocale();

async function expectMainContentLinkMovesFocus(page: Page) {
  await page.bringToFront();
  await expect(page.getByTestId("app.main")).toBeVisible();
  await page.evaluate(() => {
    (document.activeElement as HTMLElement | null)?.blur();
  });
  await page.keyboard.press("Tab");
  const link = page.getByTestId("app.main-link");
  await expect(link).toBeFocused();

  await page.keyboard.press("Enter");
  await expect(page.getByTestId("app.main")).toBeFocused();
}

test("the main-content link moves focus into the main landmark in every shell", async ({
  page,
}) => {
  await page.goto(`/${LOCALE}/sign_in`);
  await expectMainContentLinkMovesFocus(page);

  await page.getByTestId("signin.email").fill("ada@example.test");
  await page.getByTestId("signin.password").fill("secret");
  await Promise.all([
    page.waitForURL(new RegExp(`\\/${LOCALE}\\/?$`)),
    page.getByTestId("signin.submit").click(),
  ]);

  await page.goto(`/${LOCALE}`);
  await expect(page.getByTestId("app.main")).toBeVisible();
  await expectMainContentLinkMovesFocus(page);

  // The core test-only dummy engine stays mounted after the examples are
  // deleted (GEN-08); its not_found action renders the bare error shell.
  const response = await page.goto(`/${LOCALE}/dummy/widgets/not_found`);
  expect(response?.status()).toBe(404);
  await expect(page.getByTestId("app.main")).toBeVisible();
  await expectMainContentLinkMovesFocus(page);
});
