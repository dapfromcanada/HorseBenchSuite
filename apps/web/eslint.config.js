import tseslint from "typescript-eslint";
import { screens } from "./eslint.screens.js";

// Module screens (modules/*/ui) live outside apps/web, so ESLint run here skips them;
// scripts/lint-modules.mjs lints them with the same rules (eslint.screens.js).
export default tseslint.config(
  { ignores: ["dist", "storybook-static", "test-results", "playwright-report", "node_modules"] },
  { files: ["**/*.{ts,tsx}"], ...screens },
  {
    // Tests drive the app from outside; they don't render looks.
    files: ["tests/**/*.ts", "playwright.config.ts"],
    rules: { "hbs/no-raw-styles": "off" },
  },
);
