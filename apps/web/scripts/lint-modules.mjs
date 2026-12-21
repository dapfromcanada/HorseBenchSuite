// Lint every module's screens (modules/*/ui/**/*.{ts,tsx}) with the app's own screen rules
// (eslint.screens.js): ESLint run inside apps/web never reaches them (overseer, 2026-12-12 and
// 2026-12-21: a React hook below an early return in inventory's screens went unlinted, and the
// Stock locations screen went blank).
//
// First it proves the lint reaches module files: a made-up module screen with a hook after an
// early return must fail react-hooks/rules-of-hooks. Then it lints the real ones and lists each
// finding under its module. Exit 1 on any finding (warnings too, like --max-warnings 0).
import { ESLint } from "eslint";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import tseslint from "typescript-eslint";
import { screens } from "../eslint.screens.js";

const web = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const repo = resolve(web, "..", "..");
const FILES = "modules/*/ui/**/*.{ts,tsx}";

const eslint = new ESLint({
  cwd: repo,
  overrideConfigFile: true,
  overrideConfig: tseslint.config({ ignores: ["**/node_modules"] }, { files: [FILES], ...screens }),
  errorOnUnmatchedPattern: false,
});

// 1. The proof.
const PROBE = `import { useState } from "react";
export function Probe({ ready }: { ready: boolean }) {
  if (!ready) return null;
  const [n] = useState(0);
  return <p>{n}</p>;
}
`;
const [probe] = await eslint.lintText(PROBE, { filePath: resolve(repo, "modules/lint_probe/ui/Probe.tsx") });
if (!probe?.messages.some((m) => m.ruleId === "react-hooks/rules-of-hooks" && m.severity === 2)) {
  console.error("lint-modules: FAILED: a hook after an early return in a module screen was not caught; the lint doesn't reach modules/*/ui.");
  process.exit(1);
}

// 2. The real module screens.
const results = await eslint.lintFiles([FILES]);
const byModule = new Map();
let problems = 0;
for (const r of results) {
  const rel = relative(repo, r.filePath).split(sep).join("/");
  const mod = rel.split("/")[1];
  const entry = byModule.get(mod) ?? { files: 0, lines: [] };
  entry.files += 1;
  for (const m of r.messages) {
    problems += 1;
    entry.lines.push(`  ${rel}:${m.line}:${m.column} ${m.severity === 2 ? "error" : "warning"} ${m.message} (${m.ruleId ?? "parse"})`);
  }
  byModule.set(mod, entry);
}
const mods = [...byModule.keys()].sort();
for (const mod of mods) {
  const e = byModule.get(mod);
  if (e.lines.length) console.log(`${mod}: ${e.lines.length} finding(s)\n${e.lines.join("\n")}`);
}
const files = results.length;
const counts = mods.map((m) => `${m} ${byModule.get(m).files}`).join(", ");
const perModule = mods.filter((m) => byModule.get(m).lines.length).map((m) => `${m} ${byModule.get(m).lines.length}`).join(", ");
if (files === 0) {
  console.error("lint-modules: FAILED: no files found in modules/*/ui.");
  process.exit(1);
}
console.log(
  problems
    ? `lint-modules: FAILED: ${problems} finding(s) in modules/*/ui (${perModule}); ${files} files checked (${counts}).`
    : `lint-modules: modules/*/ui clean: ${files} files (${counts}); the hook-after-return probe was caught.`,
);
process.exit(problems ? 1 : 0);
