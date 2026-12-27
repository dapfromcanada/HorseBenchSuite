import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig } from "@playwright/test";
import shell from "../../../../apps/web/playwright.config";

/**
 * scheduling's own run of the screen tests it writes for shell's apps/web/tests: shell's setup and
 * servers, only this folder's specs. Not part of run_all; shell places each spec (the "e2e"
 * project). Needs a link at modules/scheduling/node_modules to apps/web/node_modules while it runs.
 */
const web = resolve(dirname(fileURLToPath(import.meta.url)), "../../../../apps/web");
const servers = Array.isArray(shell.webServer) ? shell.webServer : shell.webServer ? [shell.webServer] : [];

export default defineConfig({
  ...shell,
  testDir: ".",
  globalSetup: resolve(web, "tests/global-setup.ts"),
  globalTeardown: resolve(web, "tests/global-teardown.ts"),
  webServer: servers.map((s) => ({ ...s, cwd: web })),
  projects: [{ name: "scheduling", testMatch: /\.spec\.ts$/, use: { viewport: { width: 1280, height: 800 } } }],
});
