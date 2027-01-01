import { defineConfig } from "@playwright/test";
import { manualsPorts, testPorts } from "./tests/ports";

/**
 * Playwright, on the LOCAL stack only (tests/local.ts refuses anything else).
 *
 *   npm test               every project: screenshots + end to end
 *   npm run test:screens   the four screens on desktop, tablet and phone, light and dark
 *   npm run test:e2e       sign in, sign out, reset with the mail catcher, isolation, auth rules
 *   npm run test:modes     hosted vs self-hosted sign-in, lock-out messages, the settings check
 *   npm run test:field     the tablet: offline app and jobs' field screens (resets around itself)
 *
 * Before: the database is reset and seeded and test passwords set (tests/global-setup.ts).
 * After: reset again, so other tests start clean (tests/global-teardown.ts).
 * One test at a time: the end-to-end tests change people's passwords and status.
 *
 * Ports: 3000 (hosted) and 3001 (self-hosted), or a test slot's from HBS_WEB_PORT and
 * HBS_WEB_PORT_SELFHOSTED (tests/ports.ts; tools/run_all.ps1 -Slot sets them). The AI service's
 * test copy (fake model, slice o) on 8787, the manuals converter's (slice 6.1) on 8788, or the
 * slot's (tests/ports.ts).
 */
const PORTS = testPorts();
const MANUALS = manualsPorts();
const BASE = PORTS.hosted;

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
  // Two copies of the app, each with its own settings folder (HBS_ENV_DIR, gitignored .env.d/):
  // hosted on 3000 (sign-in through the directory; every suite but "modes" uses it) and
  // self-hosted on 3001 (straight to the database); a test slot moves both. Never reuse a server already running: it
  // could be in the other mode.
  webServer: [
    {
      command: `node scripts/write-env-local.mjs --dir .env.d/hosted && npm run dev -- --port ${PORTS.webPort}`,
      env: { HBS_ENV_DIR: ".env.d/hosted", VITE_HBS_AI_URL: PORTS.ai, VITE_HBS_MANUALS_URL: MANUALS.manuals },
      url: `${BASE}/sign-in`,
      reuseExistingServer: false,
      timeout: 120_000,
    },
    {
      command: `node scripts/write-env-local.mjs --self-hosted --dir .env.d/self-hosted && npm run dev -- --port ${PORTS.selfHostedPort}`,
      env: { HBS_ENV_DIR: ".env.d/self-hosted", VITE_HBS_AI_URL: PORTS.ai, VITE_HBS_MANUALS_URL: MANUALS.manuals },
      url: `${PORTS.selfHosted}/sign-in`,
      reuseExistingServer: false,
      timeout: 120_000,
    },
    {
      // The AI service with the fake model (modules/ai/service --fake): fixed questions, no AI key,
      // local database only. Only the hosted copy may call it (HBS_AI_APP_URL, CORS).
      command: `node scripts/run-ai-service.mjs --port ${PORTS.aiPort} --app-url ${BASE}`,
      port: PORTS.aiPort,
      reuseExistingServer: false,
      timeout: 60_000,
    },
    {
      // The manuals converter (modules/manuals/service, slice 6.1): Add manual uploads a PDF, then
      // asks it to read the pages. Local database only; only the hosted copy may call it (CORS).
      command: `node scripts/run-manuals-service.mjs --port ${MANUALS.manualsPort} --app-url ${BASE}`,
      port: MANUALS.manualsPort,
      reuseExistingServer: false,
      timeout: 60_000,
    },
  ],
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
      testMatch: /(e2e|setup|modules|jobs-my-jobs-link|menu-prices|sign-in-fixes|ports|sticky-headings|ask|forgot-empty|permissions|settings|quotes-menu|buy-menu|wrong-address|not-found|customers-explore|save-click|leave-guard|schedule-one-read|ai-approve-all-once|work-order-scans)\.spec\.ts/,
      use: { viewport: { width: 1280, height: 800 } },
    },
    {
      // Slice (j): the tablet (jobs' field screens and the offline app). These change the
      // database, so each file resets it before and after itself; each makes its own tablet,
      // phone or desktop window.
      name: "field",
      testMatch: /(offline|jobs-field|offline-reload|offline-menu|recall-work|offline-hang|sw-console|refusals|suggest-techs|jobs-work-orders|jobs-cert-warnings|work-orders-setting|offline-work-orders|offline-documents|time-per-person-setting|jobs-tablet-work-orders|jobs-work-order-field-work|jobs-tablet-documents|jobs-quotes|jobs-billing|jobs-work-order-crew|jobs-to-buy|jobs-explore|jobs-out-words|jobs-pass3|jobs-planning|jobs-vendors|jobs-wo-parts-refresh|jobs-explore-p5|people-explore|scheduling-read-only|jobs-explore-15|jobs-explore-16|jobs-explore-17|table-headings|long-names|manufacturing|schedule-certs-off|people-change-role|manuals)\.spec\.ts/,
      use: { viewport: { width: 1280, height: 800 } },
    },
    {
      // Hosted vs self-hosted sign-in, the lock-out messages, and the settings check.
      name: "modes",
      testMatch: /modes\.spec\.ts/,
      use: { viewport: { width: 1280, height: 800 } },
    },
  ],
});
