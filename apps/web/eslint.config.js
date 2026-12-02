import js from "@eslint/js";
import reactHooks from "eslint-plugin-react-hooks";
import globals from "globals";
import tseslint from "typescript-eslint";
import hbs from "./eslint-rules/no-raw-styles.js";

export default tseslint.config(
  { ignores: ["dist", "storybook-static", "test-results", "playwright-report", "node_modules"] },
  {
    files: ["**/*.{ts,tsx}"],
    extends: [js.configs.recommended, ...tseslint.configs.recommended],
    languageOptions: { ecmaVersion: 2022, globals: { ...globals.browser, ...globals.node } },
    plugins: { "react-hooks": reactHooks, hbs },
    rules: {
      ...reactHooks.configs.recommended.rules,
      // GUI_Standards.md §3: no raw colours, one-off sizes or inline styles in components.
      "hbs/no-raw-styles": "error",
    },
  },
  {
    // Tests drive the app from outside; they don't render looks.
    files: ["tests/**/*.ts", "playwright.config.ts"],
    rules: { "hbs/no-raw-styles": "off" },
  },
);
