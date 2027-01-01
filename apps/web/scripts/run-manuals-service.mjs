// Start the manuals converter's TEST copy (modules/manuals/service, `python -m hbs_manuals.server`,
// slice 6.1) for the Playwright runs: Add manual uploads a PDF, then asks it to read the pages.
// Playwright starts this as a web server (playwright.config.ts) and stops it at the end.
//
//   node scripts/run-manuals-service.mjs --port <port> --app-url <the hosted app's address>
//
// The database address and keys come from `npx supabase status` (follows SUPABASE_WORKDIR on a test
// slot) and go only into the service's own environment: never written to a file or printed.
// Refuses anything that isn't 127.0.0.1 or localhost. Same shape as run-ai-service.mjs.
import { execFileSync, spawn } from "node:child_process";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "..", "..", "..");
const serviceDir = resolve(repo, "modules", "manuals", "service");

const args = process.argv.slice(2);
const arg = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const port = Number(arg("--port"));
const appUrl = arg("--app-url") ?? "";
if (!Number.isInteger(port) || port < 1024 || port > 65535) {
  console.error("manuals-service: --port must be a port from 1024 to 65535");
  process.exit(2);
}
const isLocal = (url) => {
  try {
    return ["127.0.0.1", "localhost"].includes(new URL(url).hostname);
  } catch {
    return false;
  }
};
if (!isLocal(appUrl)) {
  console.error("manuals-service: --app-url must be the app's address on 127.0.0.1 or localhost");
  process.exit(2);
}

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
  console.error("manuals-service: the local Supabase stack isn't running (npx supabase start).");
  process.exit(3);
}
if (!isLocal(status.API_URL)) {
  console.error(`manuals-service: refusing a non-local database (${status.API_URL}).`);
  process.exit(3);
}

const python = process.platform === "win32" ? "python" : "python3";
const child = spawn(python, ["-m", "hbs_manuals.server", "--port", String(port)], {
  cwd: serviceDir,
  stdio: "inherit",
  env: {
    ...process.env,
    SUPABASE_URL: status.API_URL,
    SUPABASE_ANON_KEY: status.ANON_KEY,
    SUPABASE_SERVICE_ROLE_KEY: status.SERVICE_ROLE_KEY,
    HBS_MANUALS_APP_URL: appUrl,
  },
});
const stop = () => child.kill();
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
child.on("exit", (code) => process.exit(code ?? 0));
