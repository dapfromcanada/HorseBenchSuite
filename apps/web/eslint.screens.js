// The lint rules for screens: the app's own (eslint.config.js) and every module's
// (modules/*/ui, scripts/lint-modules.mjs). One copy, so the two can't drift apart.
import js from "@eslint/js";
import reactHooks from "eslint-plugin-react-hooks";
import globals from "globals";
import tseslint from "typescript-eslint";
import hbs from "./eslint-rules/no-raw-styles.js";

export const screens = {
  extends: [js.configs.recommended, ...tseslint.configs.recommended],
  languageOptions: { ecmaVersion: 2022, globals: { ...globals.browser, ...globals.node } },
  plugins: { "react-hooks": reactHooks, hbs },
  rules: {
    ...reactHooks.configs.recommended.rules,
    // GUI_Standards.md §3: no raw colours, one-off sizes or inline styles in components.
    "hbs/no-raw-styles": "error",
  },
};
