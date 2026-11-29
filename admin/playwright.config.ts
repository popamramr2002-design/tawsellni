import { defineConfig, devices } from '@playwright/test';
import { existsSync } from 'node:fs';
import path from 'node:path';

// Playwright runs outside Next.js, so Next does not load admin/.env.local for us.
// Load it here; values already exported in the shell keep precedence.
const envFile = path.join(__dirname, '.env.local');
if (existsSync(envFile)) process.loadEnvFile(envFile);

// Browserless managed Chromium over CDP — https://docs.browserless.io/baas/quick-start
const token = process.env.BROWSERLESS_TOKEN ?? '';
const browserlessEndpoint = token
  ? `wss://production-sfo.browserless.io?token=${encodeURIComponent(token)}`
  : undefined;

export default defineConfig({
  testDir: './e2e',
  timeout: 90_000,
  expect: { timeout: 15_000 },
  // A free Browserless plan allows one concurrent session, so keep it serial.
  fullyParallel: false,
  workers: 1,
  use: {
    ...devices['Desktop Chrome'],
    // When the token is present Playwright drives the remote browser instead of
    // launching Chromium locally; without it the e2e suite skips itself.
    connectOptions: browserlessEndpoint ? { wsEndpoint: browserlessEndpoint } : undefined,
  },
  projects: [{ name: 'browserless-chromium' }],
});
