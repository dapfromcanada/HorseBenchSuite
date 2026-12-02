import { defineConfig } from "@playwright/test";

/**
 * Playwright, on the LOCAL stack only (tests/local.ts refuses anything else).
 *
 *   npm test               every project: screenshots + end to end
 *   npm run test:screens   the four screens on desktop, tablet and phone, light and dark
 *   npm run test:e2e       sign in, sign out, reset with the mail catcher, isolation, auth rules
 *
 * Before: the database is reset and seeded and test passwords set (tests/global-setup.ts).
 * After: reset again, so other tests start clean (tests/global-teardown.ts).
 * One test at a time: the end-to-end tests change people's passwords and status.
 */
const BASE = "http://127.0.0.1:3000";

export default defineConfig({
  testDir: "./tests",
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: [["list"]],
  timeout: 60_000,
  expect: { toHaveScreenshot: { maxDiffPixels: 0 } },
  globalSetup: "./tests/global-setup.ts",
  globalTeardown: "./tests/global-teardown.ts",
  use: { baseURL: BASE, trace: "retain-on-failure", browserName: "chromium" },
  webServer: {
    // .env.local first, so Vite starts with the local address and anon key.
    command: "npm run env:local && npm run dev",
    url: `${BASE}/sign-in`,
    reuseExistingServer: true,
    timeout: 120_000,
  },
  projects: [
    {
      name: "screens-desktop",
      testMatch: /screens\.spec\.ts/,
      use: { viewport: { width: 1280, height: 800 }, hasTouch: false, isMobile: false },
    },
    {
      name: "screens-tablet",
      testMatch: /screens\.spec\.ts/,
      use: { viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true },
    },
    {
      name: "screens-phone",
      testMatch: /screens\.spec\.ts/,
      use: { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true },
    },
    {
      name: "e2e",
      testMatch: /e2e\.spec\.ts/,
      use: { viewport: { width: 1280, height: 800 } },
    },
  ],
});
