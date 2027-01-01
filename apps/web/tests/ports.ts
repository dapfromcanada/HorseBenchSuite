/**
 * Where the test copies of the app and the mail catcher are, for one test run.
 *
 * Normally (nothing set): hosted app on 3000, self-hosted on 3001, mail catcher on 54324, as
 * always. A run on a test slot (tools/run_all.ps1 -Slot, tools/slots.py) sets:
 *   HBS_WEB_PORT             hosted app port (slot N: 3000 + 10*N)
 *   HBS_WEB_PORT_SELFHOSTED  self-hosted app port (slot N: 3001 + 10*N)
 *   HBS_MAILPIT_URL          mail catcher (slot N: http://127.0.0.1:54324 + 1000*N)
 * The AI service's test copy (the fake model, slice o) goes on HBS_AI_PORT when set; otherwise on
 * 8787 plus the hosted port's distance from 3000 (8787 normally, 8797 on slot 1), so slots never
 * share it.
 * The database side needs nothing here: every `npx supabase` follows SUPABASE_WORKDIR by itself.
 * A port that isn't a whole number from 1024 to 65535, or a mail catcher that isn't on 127.0.0.1
 * or localhost, stops the run.
 */
export type Env = Readonly<Record<string, string | undefined>>;

export type TestPorts = {
  webPort: number;
  selfHostedPort: number;
  hosted: string;
  selfHosted: string;
  mailpit: string;
  aiPort: number;
  ai: string;
};

function port(value: string | undefined, fallback: number, name: string): number {
  if (value === undefined || value.trim() === "") return fallback;
  const n = Number(value.trim());
  if (!Number.isInteger(n) || n < 1024 || n > 65535) {
    throw new Error(`${name} must be a port from 1024 to 65535, not "${value}"`);
  }
  return n;
}

export function testPorts(env: Env = process.env): TestPorts {
  const webPort = port(env.HBS_WEB_PORT, 3000, "HBS_WEB_PORT");
  const selfHostedPort = port(env.HBS_WEB_PORT_SELFHOSTED, 3001, "HBS_WEB_PORT_SELFHOSTED");
  if (webPort === selfHostedPort) {
    throw new Error(`HBS_WEB_PORT and HBS_WEB_PORT_SELFHOSTED are both ${webPort}; the two app copies need two ports`);
  }
  const mailpit = (env.HBS_MAILPIT_URL ?? "").trim().replace(/\/+$/, "") || "http://127.0.0.1:54324";
  let host: string;
  try {
    host = new URL(mailpit).hostname;
  } catch {
    throw new Error(`HBS_MAILPIT_URL isn't an address: "${mailpit}"`);
  }
  if (host !== "127.0.0.1" && host !== "localhost") {
    throw new Error(`refusing a non-local mail catcher: ${mailpit}`);
  }
  const aiPort = port(env.HBS_AI_PORT, 8787 + (webPort - 3000), "HBS_AI_PORT");
  if (aiPort === webPort || aiPort === selfHostedPort) {
    throw new Error(`HBS_AI_PORT ${aiPort} is one of the app copies' ports`);
  }
  return {
    webPort,
    selfHostedPort,
    hosted: `http://127.0.0.1:${webPort}`,
    selfHosted: `http://127.0.0.1:${selfHostedPort}`,
    mailpit,
    aiPort,
    ai: `http://127.0.0.1:${aiPort}`,
  };
}

/**
 * The manuals converter's test copy (modules/manuals/service, slice 6.1): HBS_MANUALS_PORT when set,
 * otherwise 8788 plus the hosted port's distance from 3000 (8788 normally, 8798 on slot 1), so slots
 * never share it and it is never the AI service's port (8787 + 10 N).
 */
export function manualsPorts(env: Env = process.env): { manualsPort: number; manuals: string } {
  const p = testPorts(env);
  const manualsPort = port(env.HBS_MANUALS_PORT, 8788 + (p.webPort - 3000), "HBS_MANUALS_PORT");
  if ([p.webPort, p.selfHostedPort, p.aiPort].includes(manualsPort)) {
    throw new Error(`HBS_MANUALS_PORT ${manualsPort} is already used by the app copies or the AI service`);
  }
  return { manualsPort, manuals: `http://127.0.0.1:${manualsPort}` };
}
