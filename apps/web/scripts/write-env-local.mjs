// Write a settings file (.env.local, gitignored) for the LOCAL stack, from
// `npx supabase status -o json`: the local API address and its PUBLIC anon key only.
//
//   node scripts/write-env-local.mjs                  hosted (default): VITE_DIRECTORY_URL/_KEY
//   node scripts/write-env-local.mjs --self-hosted    self-hosted: VITE_SUPABASE_URL/_ANON_KEY
//   ... --dir <folder>                                write <folder>/.env.local (default: apps/web)
//
// Locally the directory and the database are the same stack (Phase 0), so both modes use the
// same address; only the setting's NAME differs. Hosted mode also needs the directory rows:
// `python tools/set_local_directory.py` after every `npx supabase db reset`.
// Refuses anything that isn't 127.0.0.1 or localhost. Never writes the service key.
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const web = resolve(here, "..");
const repo = resolve(web, "..", "..");

const args = process.argv.slice(2);
const selfHosted = args.includes("--self-hosted");
const dirAt = args.indexOf("--dir");
const outDir = dirAt >= 0 && args[dirAt + 1] ? resolve(web, args[dirAt + 1]) : web;
const out = resolve(outDir, ".env.local");

let status;
try {
  const raw = execFileSync("npx", ["supabase", "status", "-o", "json"], {
    cwd: repo,
    encoding: "utf8",
    shell: process.platform === "win32",
    stdio: ["ignore", "pipe", "ignore"],
  });
  status = JSON.parse(raw.slice(raw.indexOf("{")));
} catch {
  console.error("env:local: the local Supabase stack isn't running (npx supabase start).");
  process.exit(3);
}

const url = new URL(status.API_URL);
if (!["127.0.0.1", "localhost"].includes(url.hostname)) {
  console.error(`env:local: refusing a non-local address (${status.API_URL}).`);
  process.exit(3);
}
const body = selfHosted
  ? `# Self-hosted: straight to this database; the directory is never called.\nVITE_SUPABASE_URL=${status.API_URL}\nVITE_SUPABASE_ANON_KEY=${status.ANON_KEY}\n`
  : `# Hosted: sign-in asks the directory first. No database address here, on purpose.\nVITE_DIRECTORY_URL=${status.API_URL}\nVITE_DIRECTORY_KEY=${status.ANON_KEY}\n`;
mkdirSync(outDir, { recursive: true });
writeFileSync(out, body);
console.log(`env:local: wrote ${out} (${selfHosted ? "self-hosted" : "hosted"}) for ${status.API_URL}`);
