import { defineConfig } from "@playwright/test";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import base from "../../../../apps/web/playwright.config";

/**
 * inventory's own Playwright staging: specs inventory writes for shell's apps/web/tests, run here
 * first with apps/web's servers and setup (a test slot's ports when HBS_WEB_PORT is set). Not part
 * of run_all; shell places each spec in apps/web/tests (the "e2e" project).
 */
const HERE = dirname(fileURLToPath(import.meta.url));
const WEB = resolve(HERE, "../../../../apps/web");
const servers = Array.isArray(base.webServer) ? base.webServer : base.webServer ? [base.webServer] : [];

export default defineConfig({
  ...base,
  testDir: HERE,
  testMatch: /\.spec\.ts$/,
  projects: undefined,
  globalSetup: resolve(WEB, "tests/global-setup.ts"),
  globalTeardown: resolve(WEB, "tests/global-teardown.ts"),
  webServer: servers.map((s) => ({ ...s, cwd: WEB })),
});