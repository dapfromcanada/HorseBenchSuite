import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { MESSAGES, readAskResult, type AskResult } from "./rules";

/**
 * Reading ai's views and functions from the screens (row rules give only the signed-in person's
 * business), and asking the AI service (modules/ai/service, POST /ask) with the person's own
 * sign-in token: the service runs the query as them, so they see only what their screens show.
 *
 * The service's address comes from the app's settings: VITE_HBS_AI_URL (the shell's .env.local),
 * default http://127.0.0.1:8787 (the service's own default). The token is sent only there.
 */

const AI_URL = ((import.meta.env.VITE_HBS_AI_URL as string | undefined) ?? "http://127.0.0.1:8787").replace(/\/+$/, "");

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

export function useMe(): { userId: string | null; role: string; business: string | null } {
  const { state } = useSession();
  if (state.status !== "signed-in") return { userId: null, role: "", business: null };
  return { userId: state.me.userId, role: state.me.role, business: state.me.businessName };
}

/** One question to the service. Never throws: a failure is the service's "not working" words. */
export async function askService(question: string): Promise<AskResult> {
  try {
    const { data } = await db().auth.getSession();
    const token = data.session?.access_token;
    if (!token) return { status: "not_asked", message: MESSAGES.signIn, sql: null, rows: null, log_id: null };
    const res = await fetch(`${AI_URL}/ask`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ question }),
    });
    return readAskResult(await res.json());
  } catch {
    return readAskResult(null);
  }
}

export type Usage = {
  allowance_cents: number;
  used_cents: number;
  left_cents: number;
  resets_on: string;
  questions: number;
};

export type PastQuestion = {
  id: string;
  question: string;
  status: string;
  answer: string | null;
  created_at: string;
};

export type PersonUsage = { user_id: string; full_name: string; questions: number; cost_cents: number };

export async function loadUsage(): Promise<Usage | null> {
  const { data, error } = await db().rpc("ai_my_usage");
  if (error) throw error;
  const row = (Array.isArray(data) ? data[0] : data) as Usage | undefined;
  return row ?? null;
}

/** The signed-in person's own past questions, newest first (office and admin see everyone's in
 * the view; the Ask page shows only their own). */
export async function loadMyQuestions(userId: string): Promise<PastQuestion[]> {
  const { data, error } = await db()
    .from("ai_question_v1")
    .select("id, question, status, answer, created_at")
    .eq("user_id", userId)
    .order("created_at", { ascending: false })
    .limit(50);
  if (error) throw error;
  return (data ?? []) as PastQuestion[];
}

export async function loadUsageByPerson(): Promise<PersonUsage[]> {
  const { data, error } = await db().rpc("ai_usage_by_person");
  if (error) throw error;
  return ((data ?? []) as PersonUsage[]).slice().sort((a, b) => b.cost_cents - a.cost_cents || a.full_name.localeCompare(b.full_name));
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/** Loads once (and again on reload()), with the shared "can't reach" error on failure. */
export function useLoad<T>(load: () => Promise<T>, code: string, screen: string) {
  const { business } = useMe();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const run = useCallback(async () => {
    try {
      setState({ status: "ready", data: await load() });
    } catch {
      setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
    }
  }, [load, code, screen, business]);
  useEffect(() => {
    void run();
  }, [run]);
  return { state, reload: run };
}
