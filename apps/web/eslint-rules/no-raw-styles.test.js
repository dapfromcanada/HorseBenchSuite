// Tests for the hbs/no-raw-styles lint rule:  npm run test:lint-rule
import { RuleTester } from "eslint";
import tseslint from "typescript-eslint";
import plugin from "./no-raw-styles.js";

const tester = new RuleTester({
  languageOptions: {
    parser: tseslint.parser,
    parserOptions: { ecmaFeatures: { jsx: true } },
  },
});

const bad = (code, count = 1) => ({
  code,
  errors: Array.from({ length: count }, () => ({ messageId: /style=/.test(code) ? "style" : "raw" })),
});

tester.run("no-raw-styles", plugin.rules["no-raw-styles"], {
  valid: [
    `const a = <div className="bg-surface text-text border border-border p-4 gap-3 rounded-card" />`,
    `const a = <div className="text-note text-body text-emphasis text-section text-title" />`,
    `const a = <div className="px-12 py-1 mt-6 -mx-2 w-full min-h-touch w-menu max-w-form h-dvh size-4" />`,
    `const a = <div className="bg-primary text-on-primary text-danger-text bg-danger-bg rounded-control" />`,
    `const a = <div className="w-1/2 opacity-60 font-medium" />`,
    `const label = "Job #12 is done";`,
    `const x = cn("flex", active ? "bg-primary" : "text-text");`,
  ],
  invalid: [
    bad(`const a = <div className="bg-[#3a7]" />`, 2), // raw colour and arbitrary value
    bad(`const a = <div className="text-[13px]" />`),
    bad(`const a = <div className="mt-[7px]" />`),
    bad(`const a = <div className="[color:red]" />`),
    bad(`const c = "#1f5f99";`),
    bad(`const c = "rgb(1, 2, 3)";`),
    bad(`const a = <div className="bg-red-500" />`),
    bad(`const a = <div className="text-blue-700" />`),
    bad(`const a = <div className="text-lg" />`),
    bad(`const a = <div className="rounded-md" />`),
    bad(`const a = <div className="shadow" />`),
    bad(`const a = <div className="p-5" />`),
    bad(`const a = <div className="mt-7" />`),
    bad(`const a = <div className="w-72" />`),
    bad("const a = `flex gap-10`;"),
    bad(`const a = <div style={{ color: "red" }} />`),
  ],
});
