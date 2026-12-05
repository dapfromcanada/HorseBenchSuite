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
  startConnection,
} from "./supabase";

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
 */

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
  | { status: "signed-in"; me: Me; session: Session; modules: MyModule[]; setup: SetupStep[] };

/** True while any required setup step isn't done (Home's "Finish setting up"). */
export function setupUnfinished(setup: readonly SetupStep[]): boolean {
  return setup.some((s) => s.required && !s.done);
}

type SessionApi = {
  state: State;
  signOut: () => Promise<void>;
  clearNotice: () => void;
  refreshSetup: () => Promise<void>;
};

const SessionContext = createContext<SessionApi | null>(null);

/** The words for a role code, if roles.name can't be read. Never the raw code "owner". */
function roleWords(code: string): string {
  if (code === "owner") return "Admin";
  return code.charAt(0).toUpperCase() + code.slice(1);
}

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

    const signedOut = (notice: string | null) =>
      setState((s) => ({ status: "signed-out", notice: notice ?? (s.status === "signed-out" ? s.notice : null) }));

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
        if (mine === current) setState({ status: "signed-out", notice: WRONG_PLACE_MESSAGE });
        return;
      }
      try {
        const loaded = await loadMe(client, session);
        if (mine !== current || client !== currentClient()) return;
        if ("notice" in loaded) {
          await client.auth.signOut({ scope: "local" });
          setState({ status: "signed-out", notice: loaded.notice });
          return;
        }
        setState({ status: "signed-in", me: loaded.me, session, modules: loaded.modules, setup: loaded.setup });
      } catch (e) {
        if (mine !== current) return;
        // Couldn't reach the database (no signal, or the page was left mid-load): keep the saved
        // session so the next try needs no new sign-in. Only a real refusal signs the person out.
        if (isNetworkFailure(e)) {
          setState({ status: "signed-out", notice: CANT_REACH_MESSAGE });
          return;
        }
        await client.auth.signOut({ scope: "local" });
        setState({ status: "signed-out", notice: "We couldn't load your account. Try signing in again." });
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
    void startConnection().then(({ notice }) => {
      if (!alive) return;
      const client = currentClient();
      if (client) listen(client);
      if (!client || notice) signedOut(notice);
    });

    return () => {
      alive = false;
      stopWatching();
      unsubscribe?.();
    };
  }, []);

  const signOut = useCallback(async () => {
    await currentClient()?.auth.signOut();
    setState({ status: "signed-out", notice: null });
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
