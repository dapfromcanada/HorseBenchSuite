import type { Session, SupabaseClient } from "@supabase/supabase-js";
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import type { MyModule } from "@/components/app/menu";
import {
  CANT_REACH_MESSAGE,
  connectedEmail,
  currentClient,
  forgetSavedSession,
  mode,
  NOT_ACTIVE_MESSAGE,
  onClientChange,
  restartConnection,
  savedSessionUserId,
  startConnection,
} from "./supabase";
import { clearAnswers, setConnection, signOutHold, startOfflineStore } from "./offline/store";

/**
 * Who is signed in, and to which business.
 *
 * After every sign-in (and on every start with a saved session) the app first asks
 * foundation_my_status() why the row rules might hide everything:
 *   active            -> read the person's own users row, business name and role name
 *   disabled          -> signed out: "This account is turned off. Ask your admin."
 *   client_not_active -> signed out: "This business's account is not active. Contact HorseBenchSuite."
 *   null (no users row) -> signed out: "This account isn't set up yet. Ask your admin."
 * Everything is read through the row rules, so the app can only ever show its own business.
 * With the person: the modules that are on (foundation_my_modules(), for the menu) and the setup
 * steps (foundation_setup_overview(), for Home and the Setup list; refreshSetup() after a save).
 *
 * Hosted: the session's email must be the email the directory was asked about; otherwise the
 * session is dropped without asking that server anything.
 *
 * No signal (slice (j), the offline app): a tablet must open with no signal. After every online
 * sign-in the person, business, role, modules and setup steps are saved in this browser
 * (hbs.offline-me). When the app starts and can't reach the server (no signal, or a device that
 * says "online" but whose network has no internet: exploratory pass 2026-12-12, E4), and the
 * session saved here is that same person's, the app opens signed in with `offline: true`: the
 * field screens work from
 * the offline store; anything that needs the database shows "We can't reach the server". Nothing
 * is decided from the saved copy: when the signal comes back the app connects again from scratch
 * (hosted: a fresh directory lookup) and loads everything from the database; a device that said
 * "online" all along is tried again every 20 s. A real refusal or a sign-out forgets the saved copy.
 *
 * Sign-out is refused while the offline store holds a job (signOutRefusal): one still out says to
 * finish it; finished work with no signal says to connect; finished work while online says to
 * check My jobs (it is being sent, or the server refused it there).
 */

export const SAVED_ME_KEY = "hbs.offline-me";

/** modules/jobs/SPEC.md, "The tablet". The plural is new wording (listed for Derek). */
export function unsyncedSignOutMessage(count: number): string {
  return count === 1
    ? "1 job isn't synced yet. Connect to the internet first."
    : `${count} jobs aren't synced yet. Connect to the internet first.`;
}

/**
 * Why sign-out is refused, or null (exploratory pass 2026-12-12, E13: "Connect to the internet"
 * while online was wrong). New words, for Derek: the "still out" and "Open My jobs" sentences.
 */
export function signOutRefusal(hold: { out: number; unsent: number; online: boolean }): string | null {
  if (hold.out > 0) {
    return hold.out === 1
      ? "1 job is still out on this tablet. Finish it in My jobs first."
      : `${hold.out} jobs are still out on this tablet. Finish them in My jobs first.`;
  }
  if (hold.unsent === 0) return null;
  if (!hold.online) return unsyncedSignOutMessage(hold.unsent);
  return hold.unsent === 1
    ? "1 job isn't synced yet. Open My jobs to check it."
    : `${hold.unsent} jobs aren't synced yet. Open My jobs to check them.`;
}

export const DISABLED_MESSAGE = "This account is turned off. Ask your admin.";
export const NO_ACCOUNT_MESSAGE = "This account isn't set up yet. Ask your admin.";
export const WRONG_PLACE_MESSAGE = "We couldn't confirm where your account lives. Sign in again.";
export { NOT_ACTIVE_MESSAGE };

export type Me = {
  userId: string;
  fullName: string;
  email: string;
  role: string;
  roleName: string;
  businessName: string;
};

/** One row of foundation_setup_overview(). */
export type SetupStep = {
  step_no: number;
  module: string;
  title: string;
  required: boolean;
  after: string[];
  screen: string;
  add_on: boolean;
  done: boolean;
  missing: string[];
  can_start: boolean;
};

type State =
  | { status: "loading" }
  | { status: "signed-out"; notice: string | null }
  | { status: "signed-in"; me: Me; session: Session | null; modules: MyModule[]; setup: SetupStep[]; offline: boolean };

type SavedMe = { userId: string; me: Me; modules: MyModule[]; setup: SetupStep[] };

function saveMe(saved: SavedMe): void {
  try {
    window.localStorage.setItem(SAVED_ME_KEY, JSON.stringify(saved));
  } catch {
    // no storage: the app just can't open offline
  }
}

function forgetMe(): void {
  try {
    window.localStorage.removeItem(SAVED_ME_KEY);
  } catch {
    // nothing saved
  }
}

/** The saved copy, only when the session saved in this browser is the same person's. */
function savedMe(): SavedMe | null {
  try {
    const raw = window.localStorage.getItem(SAVED_ME_KEY);
    const saved = raw ? (JSON.parse(raw) as SavedMe) : null;
    const uid = savedSessionUserId();
    return saved && uid && saved.userId === uid && saved.me?.userId === uid ? saved : null;
  } catch {
    return null;
  }
}

/** True while any required setup step isn't done (Home's "Finish setting up"). */
export function setupUnfinished(setup: readonly SetupStep[]): boolean {
  return setup.some((s) => s.required && !s.done);
}

type SessionApi = {
  state: State;
  /** Resolves to null when signed out, or the sentence saying why it was refused. */
  signOut: () => Promise<string | null>;
  clearNotice: () => void;
  refreshSetup: () => Promise<void>;
};

const SessionContext = createContext<SessionApi | null>(null);

/** The words for a role code, if roles.name can't be read. Never the raw code "owner". */
function roleWords(code: string): string {
  if (code === "owner") return "Admin";
  return code.charAt(0).toUpperCase() + code.slice(1);
}

/** How long a start may wait for the server before the saved copy opens (X7). */
const SLOW_START_MS = 6_000;

type Loaded = { me: Me; modules: MyModule[]; setup: SetupStep[] } | { notice: string };

/**
 * A request that never got an answer: the browser's fetch failed (offline, aborted). supabase-js
 * hands these back as an error with no code and the fetch's message; the database's own refusals
 * always carry a code.
 */
function isNetworkFailure(e: unknown): boolean {
  if (e instanceof TypeError) return true;
  if (!e || typeof e !== "object") return false;
  const { code, message } = e as { code?: unknown; message?: unknown };
  return (code === undefined || code === "") && typeof message === "string" && /fetch|network|abort/i.test(message);
}

async function loadSetup(client: SupabaseClient): Promise<SetupStep[]> {
  const { data, error } = await client.rpc("foundation_setup_overview");
  if (error) throw error;
  return (data ?? []) as SetupStep[];
}

async function loadMe(client: SupabaseClient, session: Session): Promise<Loaded> {
  const { data: why, error: e0 } = await client.rpc("foundation_my_status");
  if (e0) throw e0;
  if (why === "disabled") return { notice: DISABLED_MESSAGE };
  if (why === "client_not_active") return { notice: NOT_ACTIVE_MESSAGE };
  if (why !== "active") return { notice: NO_ACCOUNT_MESSAGE };

  const uid = session.user.id;
  const { data: user, error } = await client
    .from("users")
    .select("id, client_id, full_name, email, role, status")
    .eq("id", uid)
    .maybeSingle();
  if (error) throw error;
  if (!user) return { notice: NO_ACCOUNT_MESSAGE };
  const [{ data: business, error: e1 }, { data: role, error: e2 }, { data: modules, error: e3 }, setup] = await Promise.all([
    client.from("clients").select("name").eq("id", user.client_id).maybeSingle(),
    client.from("roles").select("name").eq("code", user.role).maybeSingle(),
    client.rpc("foundation_my_modules"),
    loadSetup(client),
  ]);
  if (e1) throw e1;
  if (e2) throw e2;
  if (e3) throw e3;
  if (!business) return { notice: NOT_ACTIVE_MESSAGE };
  return {
    me: {
      userId: uid,
      fullName: user.full_name as string,
      email: user.email as string,
      role: user.role as string,
      roleName: (role?.name as string | undefined) ?? roleWords(user.role as string),
      businessName: business.name as string,
    },
    modules: (modules ?? []) as MyModule[],
    setup,
  };
}

export function SessionProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<State>({ status: "loading" });

  useEffect(() => {
    let alive = true;
    let current = 0;
    let unsubscribe: (() => void) | null = null;

    startOfflineStore();
    let offlineNow = false;
    // Until the first answer (signed in, signed out or opened offline) the screen says "Loading".
    let stillLoading = true;

    const signedOut = (notice: string | null) => {
      stillLoading = false;
      offlineNow = false;
      setConnection(null, null);
      setState((s) => ({ status: "signed-out", notice: notice ?? (s.status === "signed-out" ? s.notice : null) }));
    };

    /**
     * No signal: open signed in from the saved copy, whether the device has no connection or says
     * "online" but the server can't be reached (E4). Nobody saved here: Sign in says "We can't
     * reach the server".
     */
    const openOffline = (): boolean => {
      const saved = savedMe();
      if (!saved) return false;
      stillLoading = false;
      if (offlineNow) return true;
      offlineNow = true;
      setConnection(null, saved.userId);
      setState({ status: "signed-in", me: saved.me, session: null, modules: saved.modules, setup: saved.setup, offline: true });
      return true;
    };

    const settle = async (client: SupabaseClient, session: Session | null) => {
      const mine = ++current;
      if (!session) {
        signedOut(null);
        return;
      }
      // Hosted: the database we are on must be the one the directory gave for this email.
      if (mode.kind === "hosted" && (session.user.email ?? "").toLowerCase() !== connectedEmail()) {
        await client.auth.signOut({ scope: "local" });
        forgetSavedSession();
        forgetMe();
        if (mine === current) signedOut(WRONG_PLACE_MESSAGE);
        return;
      }
      try {
        const loaded = await loadMe(client, session);
        if (mine !== current || client !== currentClient()) return;
        if ("notice" in loaded) {
          await client.auth.signOut({ scope: "local" });
          forgetMe();
          signedOut(loaded.notice);
          return;
        }
        saveMe({ userId: loaded.me.userId, me: loaded.me, modules: loaded.modules, setup: loaded.setup });
        stillLoading = false;
        offlineNow = false;
        setConnection(client, loaded.me.userId);
        setState({ status: "signed-in", me: loaded.me, session, modules: loaded.modules, setup: loaded.setup, offline: false });
      } catch (e) {
        if (mine !== current) return;
        // Couldn't reach the database (no signal, or the page was left mid-load): keep the saved
        // session so the next try needs no new sign-in. Open offline if this person was signed in
        // here before. Only a real refusal signs the person out.
        if (isNetworkFailure(e)) {
          if (!openOffline()) signedOut(CANT_REACH_MESSAGE);
          return;
        }
        await client.auth.signOut({ scope: "local" });
        forgetMe();
        signedOut("We couldn't load your account. Try signing in again.");
      }
    };

    let listening: SupabaseClient | null = null;
    const listen = (client: SupabaseClient | null) => {
      if (client === listening) return;
      unsubscribe?.();
      unsubscribe = null;
      listening = client;
      if (!client) return;
      const { data } = client.auth.onAuthStateChange((event, session) => {
        if (client !== currentClient()) return;
        // Token refreshes keep the same person; don't reload for them.
        if (event === "TOKEN_REFRESHED" || event === "USER_UPDATED") {
          setState((s) => (s.status === "signed-in" && session ? { ...s, session } : s));
          return;
        }
        // Leave the auth callback before calling Supabase again (supabase-js advice).
        setTimeout(() => void settle(client, session), 0);
      });
      unsubscribe = () => {
        data.subscription.unsubscribe();
        listening = null;
      };
    };

    const stopWatching = onClientChange(listen);
    const begin = (start: () => Promise<{ notice: string | null }>) =>
      void start().then(async ({ notice }) => {
        if (!alive) return;
        const client = currentClient();
        // Hosted with no signal: the directory couldn't be asked. Open offline if we can.
        if (notice === CANT_REACH_MESSAGE && openOffline()) return;
        if (client) listen(client);
        if (!client || notice) {
          signedOut(notice);
          return;
        }
        // A fresh start after being offline: the auth listener won't fire again, so settle now.
        if (start === restartConnection) {
          const { data } = await client.auth.getSession();
          await settle(client, data.session);
        }
      });
    begin(startConnection);

    // The server takes the requests but never answers (a hung gateway, barn Wi-Fi): after a short
    // wait, open the saved copy as with no signal (X7, explore pass 2026-12-18). If the answer comes
    // later, settle switches to online as usual; the retry below keeps trying meanwhile.
    const slowStart = window.setTimeout(() => {
      if (alive && stillLoading) openOffline();
    }, SLOW_START_MS);

    // The signal came back while the app was open offline: connect again from scratch.
    const onOnline = () => {
      if (offlineNow) begin(restartConnection);
    };
    window.addEventListener("online", onOnline);
    // Opened offline while the device says "online" (no "online" event will come): try again.
    const retry = window.setInterval(() => {
      if (offlineNow && navigator.onLine) begin(restartConnection);
    }, 20_000);

    return () => {
      alive = false;
      stopWatching();
      unsubscribe?.();
      window.removeEventListener("online", onOnline);
      window.clearInterval(retry);
      window.clearTimeout(slowStart);
    };
  }, []);

  const signOut = useCallback(async (): Promise<string | null> => {
    const refused = signOutRefusal(signOutHold());
    if (refused) return refused;
    await clearAnswers().catch(() => undefined);
    forgetMe();
    const client = currentClient();
    if (client) {
      // With no signal the server can't be told; signing out on this device is what matters.
      const { error } = await client.auth.signOut();
      if (error) await client.auth.signOut({ scope: "local" });
    }
    forgetSavedSession();
    setConnection(null, null);
    setState({ status: "signed-out", notice: null });
    return null;
  }, []);
  const clearNotice = useCallback(() => {
    setState((s) => (s.status === "signed-out" ? { ...s, notice: null } : s));
  }, []);
  const refreshSetup = useCallback(async () => {
    const client = currentClient();
    if (!client) return;
    const setup = await loadSetup(client);
    setState((s) => (s.status === "signed-in" ? { ...s, setup } : s));
  }, []);

  const api = useMemo(() => ({ state, signOut, clearNotice, refreshSetup }), [state, signOut, clearNotice, refreshSetup]);
  return <SessionContext.Provider value={api}>{children}</SessionContext.Provider>;
}

export function useSession(): SessionApi {
  const api = useContext(SessionContext);
  if (!api) throw new Error("useSession outside SessionProvider");
  return api;
}
