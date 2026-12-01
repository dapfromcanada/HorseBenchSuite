import type { Session } from "@supabase/supabase-js";
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { supabase } from "./supabase";

/**
 * Who is signed in, and to which business.
 *
 * After every sign-in (and on every start with a saved session) the person's own `users` row,
 * business name and role name are read through the row rules, so the app can only ever show
 * its own business. A disabled person, or one with no `users` row, sees no rows at all (the
 * row rules match nothing): they are signed out with the spec's message.
 */

export const DISABLED_MESSAGE = "This account is turned off. Ask your owner.";

export type Me = {
  userId: string;
  fullName: string;
  email: string;
  role: string;
  roleName: string;
  businessName: string;
};

type State =
  | { status: "loading" }
  | { status: "signed-out"; notice: string | null }
  | { status: "signed-in"; me: Me; session: Session };

type SessionApi = {
  state: State;
  signOut: () => Promise<void>;
  clearNotice: () => void;
};

const SessionContext = createContext<SessionApi | null>(null);

async function loadMe(session: Session): Promise<Me | null> {
  const uid = session.user.id;
  const { data: user, error } = await supabase
    .from("users")
    .select("id, client_id, full_name, email, role, status")
    .eq("id", uid)
    .maybeSingle();
  if (error) throw error;
  if (!user || user.status === "disabled") return null;
  const [{ data: client, error: e1 }, { data: role, error: e2 }] = await Promise.all([
    supabase.from("clients").select("name").eq("id", user.client_id).maybeSingle(),
    supabase.from("roles").select("name").eq("code", user.role).maybeSingle(),
  ]);
  if (e1) throw e1;
  if (e2) throw e2;
  if (!client) return null;
  return {
    userId: uid,
    fullName: user.full_name as string,
    email: user.email as string,
    role: user.role as string,
    roleName: (role?.name as string | undefined) ?? (user.role as string),
    businessName: client.name as string,
  };
}

export function SessionProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<State>({ status: "loading" });

  useEffect(() => {
    let current = 0;
    const settle = async (session: Session | null) => {
      const mine = ++current;
      if (!session) {
        setState((s) => ({ status: "signed-out", notice: s.status === "signed-out" ? s.notice : null }));
        return;
      }
      try {
        const me = await loadMe(session);
        if (mine !== current) return;
        if (!me) {
          await supabase.auth.signOut();
          setState({ status: "signed-out", notice: DISABLED_MESSAGE });
          return;
        }
        setState({ status: "signed-in", me, session });
      } catch {
        if (mine !== current) return;
        await supabase.auth.signOut();
        setState({ status: "signed-out", notice: "We couldn't load your account. Try signing in again." });
      }
    };
    const { data } = supabase.auth.onAuthStateChange((event, session) => {
      // Token refreshes keep the same person; don't reload for them.
      if (event === "TOKEN_REFRESHED" || event === "USER_UPDATED") {
        setState((s) => (s.status === "signed-in" && session ? { ...s, session } : s));
        return;
      }
      // Leave the auth callback before calling Supabase again (supabase-js advice).
      setTimeout(() => void settle(session), 0);
    });
    return () => data.subscription.unsubscribe();
  }, []);

  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
    setState({ status: "signed-out", notice: null });
  }, []);
  const clearNotice = useCallback(() => {
    setState((s) => (s.status === "signed-out" ? { ...s, notice: null } : s));
  }, []);

  const api = useMemo(() => ({ state, signOut, clearNotice }), [state, signOut, clearNotice]);
  return <SessionContext.Provider value={api}>{children}</SessionContext.Provider>;
}

export function useSession(): SessionApi {
  const api = useContext(SessionContext);
  if (!api) throw new Error("useSession outside SessionProvider");
  return api;
}
