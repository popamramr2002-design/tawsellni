import { expect, test } from '@playwright/test';

// This suite drives a Browserless managed browser (see playwright.config.ts).
// Without BROWSERLESS_TOKEN the tests skip instead of failing, so the vitest
// suite and CI stay green for contributors who have no Browserless account.
test.skip(
  !process.env.BROWSERLESS_TOKEN,
  'BROWSERLESS_TOKEN is not set — add it to admin/.env.local to run the Browserless suite.',
);

test('connects through the Browserless CDP endpoint from env', async ({ browser }, testInfo) => {
  expect(testInfo.project.use.connectOptions?.wsEndpoint).toContain('browserless.io');
  expect(browser.isConnected()).toBe(true);
});

test('loads a public page in the remote browser', async ({ page }) => {
  await page.goto('https://example.com/');
  await expect(page).toHaveTitle(/Example Domain/);
  await expect(page.getByRole('heading', { name: 'Example Domain' })).toBeVisible();
});
