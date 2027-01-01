import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { MESSAGES, readAnswer, readConvertResult, type Answer, type ConvertResult } from "./rules";

/**
 * Reading manuals' tables and functions from the screens (row rules give only the signed-in
 * person's business), uploading a manual's PDF to bucket `manuals`, and asking two services with
 * the person's own sign-in token:
 *   the manuals converter (modules/manuals/service, POST /convert) at VITE_HBS_MANUALS_URL,
 *     default http://127.0.0.1:8788;
 *   the ai service (modules/ai/service, POST /manuals/ask) at VITE_HBS_AI_URL, default
 *     http://127.0.0.1:8787.
 * The token is sent only there.
 */

const MANUALS_URL = ((import.meta.env.VITE_HBS_MANUALS_URL as string | undefined) ?? "http://127.0.0.1:8788").replace(/\/+$/, "");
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

/**
 * foundation_caller_can('manuals'): may this person add and archive manuals? False until it
 * answers (and if it can't): a hidden button is only for show, the database refuses anyway, and a
 * button that shows then disappears is worse than one that shows a moment late.
 */
export function useCanManage(): boolean {
  const { userId } = useMe();
  const [can, setCan] = useState(false);
  useEffect(() => {
    setCan(false);
    if (!userId) return;
    let live = true;
    const client = currentClient();
    if (!client) return;
    client.rpc("foundation_caller_can", { permission: "manuals" }).then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setCan(data);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [userId]);
  return can;
}

export type ManualRow = {
  id: string;
  title: string;
  make: string | null;
  model: string | null;
  pages: number | null;
  status: string;
  failed_reason: string | null;
  archived_at: string | null;
  created_at: string;
  file_path: string;
};

const MANUAL_COLUMNS = "id, title, make, model, pages, status, failed_reason, archived_at, created_at, file_path";

export type Hit = {
  manual_id: string;
  title: string;
  make: string | null;
  model: string | null;
  page: number;
  snippet: string;
  rank: number;
};

export type PageRow = { page: number; body: string };

function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
}

export async function loadManuals(): Promise<ManualRow[]> {
  return ((must(await db().from("manuals").select(MANUAL_COLUMNS).order("title")) ?? []) as ManualRow[]);
}

export async function loadManual(id: string): Promise<{ manual: ManualRow; pages: PageRow[] } | null> {
  const client = db();
  const [m, p] = await Promise.all([
    client.from("manuals").select(MANUAL_COLUMNS).eq("id", id).maybeSingle(),
    client.from("manual_pages").select("page, body").eq("manual_id", id).order("page"),
  ]);
  const manual = must(m) as ManualRow | null;
  if (!manual) return null;
  return { manual, pages: (must(p) ?? []) as PageRow[] };
}

export async function searchManuals(q: string): Promise<Hit[]> {
  return ((must(await db().rpc("manuals_search", { q, max: 50 })) ?? []) as Hit[]);
}

/** A database refusal in the spec's words, else null (the screen then shows its own words). */
export function specMessage(e: unknown): string | null {
  const message = (e as { message?: unknown } | null)?.message;
  if (typeof message !== "string") return null;
  return (Object.values(MESSAGES) as string[]).includes(message) ? message : null;
}

export async function setArchived(id: string, archived: boolean): Promise<void> {
  must(await db().rpc("manuals_set_archived", { manual_id: id, archived }));
}

/**
 * Add a manual: the row (the database checks the switch, PDF name, size, title, make and model),
 * then the file at its file_path, then ask the converter to read it. Returns the new id and the
 * converter's answer. A refusal before the file is sent throws with the database's words.
 */
export async function addManual(fields: { title: string; make: string; model: string; file: File }): Promise<{
  id: string;
  result: ConvertResult;
}> {
  const client = db();
  const id = must(
    await client.rpc("manuals_add", {
      title: fields.title.trim(),
      make: fields.make.trim() || null,
      model: fields.model.trim() || null,
      file_name: fields.file.name,
      file_bytes: fields.file.size,
    }),
  ) as string;
  const row = must(await client.from("manuals").select("file_path").eq("id", id).single()) as { file_path: string };
  const up = await client.storage.from("manuals").upload(row.file_path, fields.file, {
    contentType: "application/pdf",
    upsert: false,
  });
  if (up.error) return { id, result: { status: "error", message: MESSAGES.uploadFailed, pages: 0 } };
  return { id, result: await readManual(id) };
}

/** Ask the converter to read a processing manual (again). Never throws. */
export async function readManual(id: string): Promise<ConvertResult> {
  try {
    const { data } = await db().auth.getSession();
    const token = data.session?.access_token;
    if (!token) return { status: "error", message: MESSAGES.signIn, pages: 0 };
    const res = await fetch(`${MANUALS_URL}/convert`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ manual_id: id }),
    });
    return readConvertResult(await res.json());
  } catch {
    return readConvertResult(null);
  }
}

/** A short-lived link to the manual's PDF, opened at a page when given. */
export async function pdfLink(filePath: string, page?: number): Promise<string> {
  const { data, error } = await db().storage.from("manuals").createSignedUrl(filePath, 600);
  if (error || !data?.signedUrl) throw error ?? new Error("no link");
  return page ? `${data.signedUrl}#page=${page}` : data.signedUrl;
}

/** One question to the ai service's manuals path. Never throws. */
export async function askManuals(question: string): Promise<Answer> {
  try {
    const { data } = await db().auth.getSession();
    const token = data.session?.access_token;
    if (!token) return { status: "not_asked", message: MESSAGES.signIn, cites: [] };
    const res = await fetch(`${AI_URL}/manuals/ask`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ question }),
    });
    return readAnswer(await res.json());
  } catch {
    return readAnswer(null);
  }
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/** Loads once (and again on reload()); a refusal in the spec's words shows as it is. */
export function useLoad<T>(load: () => Promise<T>, code: string, screen: string) {
  const { business } = useMe();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const run = useCallback(async () => {
    try {
      setState({ status: "ready", data: await load() });
    } catch (e) {
      setState({ status: "failed", error: makeError(specMessage(e) ?? CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
    }
  }, [load, code, screen, business]);
  useEffect(() => {
    void run();
  }, [run]);
  return { state, reload: run };
}

/** Ask before leaving a form with unsaved changes (GUI_Standards.md §10): closing or reloading the tab. */
export function useLeaveGuard(dirty: boolean): void {
  useEffect(() => {
    if (!dirty) return;
    const ask = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [dirty]);
}
