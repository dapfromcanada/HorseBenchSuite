// Write apps/web/.env.local (gitignored) from `npx supabase status -o json`: the LOCAL API
// address and its public anon key. Refuses anything that isn't 127.0.0.1 or localhost.
// Never writes the service key.
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "..", "..", "..");
const out = resolve(here, "..", ".env.local");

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
writeFileSync(out, `VITE_SUPABASE_URL=${status.API_URL}\nVITE_SUPABASE_ANON_KEY=${status.ANON_KEY}\n`);
console.log(`env:local: wrote ${out} for ${status.API_URL}`);
