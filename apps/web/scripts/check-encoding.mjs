// Fails if a source file under apps/web/src or modules/*/ui starts with a byte-order mark or holds
// mojibake: UTF-8 text read as Windows-1252 and saved again ("Loading\u2026" becomes "Loading\u00e2\u20ac\u00a6").
// Windows PowerShell 5.1 does both by default (Get-Content without -Encoding, Set-Content
// -Encoding utf8). A person would see the garbled words, and the screenshots don't cover every
// screen. Run by `npm run lint` and by eslint-rules/check-encoding.test.js.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const WEB = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const REPO = resolve(WEB, "..", "..");
// The files that are built and shown. Not .json: a BOM there is harmless (TypeScript reads it), and
// no person sees a config file.
const SOURCE = /\.(tsx?|jsx?|mjs|css|html)$/;

/** What mojibake looks like: "\u00e2\u20ac" (the start of \u2026 \u2014 ' "), "\u00c3" (\u00e9 \u00fc ...), "\u00c2" (a stray non-breaking
 * space), and U+FFFD, the "couldn't read this byte" mark. */
export const MOJIBAKE = ["\u00e2\u20ac", "\u00c3", "\u00c2", "\ufffd"];

/** The problems in one file's bytes, as words; empty means fine. */
export function problemsIn(bytes) {
  const found = [];
  if (bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
    found.push("starts with a byte-order mark");
  }
  const lines = bytes.toString("utf8").split("\n");
  lines.forEach((line, i) => {
    for (const bad of MOJIBAKE) {
      if (line.includes(bad)) {
        found.push(`line ${i + 1} has garbled text "${bad}": ${line.trim().slice(0, 80)}`);
        break;
      }
    }
  });
  return found;
}

function walk(dir, out) {
  for (const name of readdirSync(dir)) {
    if (name === "node_modules") continue;
    const full = join(dir, name);
    if (statSync(full).isDirectory()) walk(full, out);
    else if (SOURCE.test(name)) out.push(full);
  }
  return out;
}

/** Every checked file: apps/web/src and each modules/<name>/ui. */
export function checkedFiles() {
  const files = walk(join(WEB, "src"), []);
  const modules = join(REPO, "modules");
  for (const m of readdirSync(modules)) {
    const ui = join(modules, m, "ui");
    try {
      if (statSync(ui).isDirectory()) walk(ui, files);
    } catch {
      // a module with no ui/ folder
    }
  }
  return files;
}

/** Every problem in the checked files, as "path: problem" with repo-relative paths. */
export function checkAll() {
  const problems = [];
  for (const f of checkedFiles()) {
    for (const p of problemsIn(readFileSync(f))) problems.push(`${relative(REPO, f).replaceAll("\\", "/")}: ${p}`);
  }
  return problems;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const problems = checkAll();
  if (problems.length) {
    console.error(`check-encoding: ${problems.length} problem(s). Save these files as UTF-8 without a BOM:`);
    for (const p of problems) console.error(`  ${p}`);
    process.exit(1);
  }
  console.log(`check-encoding: ${checkedFiles().length} files, no BOM, no garbled text.`);
}
