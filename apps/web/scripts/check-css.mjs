// The CSS half of the "no raw values" rule (GUI_Standards.md §3): only src/styles/tokens.css may
// hold raw colours or pixel sizes. Every other .css file under src/ may only use var(--hbs-*).
// Exit 0 pass, 2 fail (CONTRACTS.md §6).
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const src = fileURLToPath(new URL("../src", import.meta.url));
const ALLOWED = new Set(["styles/tokens.css"]);
const RAW = [
  [/#[0-9a-fA-F]{3,8}\b/, "a raw colour"],
  [/\b(?:rgba?|hsla?|oklch|oklab|color-mix)\(/, "a raw colour function"],
  [/\b\d*\.?\d+(?:px|rem|em|pt)\b/, "a raw size"],
];

function walk(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : [path];
  });
}

const problems = [];
for (const file of walk(src).filter((f) => f.endsWith(".css"))) {
  const rel = relative(src, file).replaceAll("\\", "/");
  if (ALLOWED.has(rel)) continue;
  readFileSync(file, "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, " "))
    .split("\n")
    .forEach((line, i) => {
      for (const [re, what] of RAW) {
        const m = re.exec(line);
        if (m) problems.push(`src/${rel}:${i + 1}: ${what} "${m[0]}" (only tokens.css may hold one)`);
      }
    });
}

if (problems.length) {
  for (const p of problems) console.error(p);
  process.exit(2);
}
console.log("check-css: only tokens.css holds raw values.");
