import { defineConfig } from "@playwright/test";

/**
 * jobs' own Playwright staging: specs jobs writes for shell's apps/web/tests, run here first
 * against a dev server on 127.0.0.1:3005 (apps/web, HBS_ENV_DIR=.env.d/hosted). Not part of
 * run_all; shell places each spec in apps/web/tests (the "field" project).
 */
export default defineConfig({
  testDir: ".",
  testMatch: /\.spec\.ts$/,
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: [["list"]],
  timeout: 120_000,
  use: { baseURL: "http://127.0.0.1:3005", browserName: "chromium", viewport: { width: 1280, height: 800 } },
});
