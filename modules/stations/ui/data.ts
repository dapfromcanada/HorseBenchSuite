import { useCallback, useEffect, useRef, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient, directoryLookup, mode } from "@/lib/supabase";
import { isDatabaseMessage, SCREEN_WORDS, type ScanAnswer } from "./rules";

/**
 * Stations' reads and writes. Own tables (read only; writes go through the functions): stations,
 * station_keys (never the hash), badges. Own views: stations_scans_v1, stations_work_order_scans_v1,
 * stations_live_v1. Own functions: stations_add_station, stations_archive_station,
 * stations_make_key, stations_revoke_key, stations_set_badge, stations_archive_badge,
 * stations_scan (the kiosk). Others' (docs/DEPENDENCIES.md): foundation_person_name_v1 (names),
 * foundation_caller_can('stations').
 */

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

export function useMe(): { userId: string | null; role: string | null; business: string | null } {
  const { state } = useSession();
  if (state.status !== "signed-in") return { userId: null, role: null, business: null };
  return { userId: state.me.userId, role: state.me.role, business: state.me.businessName };
}

/** May the signed-in person manage stations ('stations')? The role's default until the database answers. */
export function useCanManage(): boolean {
  const { userId, role } = useMe();
  const [can, setCan] = useState<boolean | null>(null);
  useEffect(() => {
    let live = true;
    setCan(null);
    if (!userId) return;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission: "stations" });
        if (live && !error && typeof data === "boolean") setCan(data);
      } catch {
        // keep the role's answer; the database decides on save
      }
    })();
    return () => {
      live = false;
    };
  }, [userId]);
  return can ?? (role === "owner" || role === "office");
}

export function saveError(e: { message: string; code?: string } | null, what: string, code: string, screen: string, business: string | null): AppError {
  if (e && isDatabaseMessage(e.message)) return makeError(e.message, `${code}-REFUSED`, screen, business);
  return makeError(`We couldn't save the ${what}. Try again.`, `${code}-${e?.code ?? "FAILED"}`, screen, business);
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/** Loads once, again on reload(); refresh() reloads quietly. everyMs > 0 refreshes on a timer (live lists). */
export function useLoad<T>(load: () => Promise<T | null>, code: string, screen: string, notFound: string, everyMs = 0) {
  const { business } = useMe();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const latest = useRef(0);
  const run = useCallback(
    async (quiet: boolean) => {
      const n = ++latest.current;
      if (!quiet) setState({ status: "loading" });
      try {
        const data = await load();
        if (n !== latest.current) return;
        if (data === null) setState({ status: "failed", error: makeError(notFound, `${code}-NOT-FOUND`, screen, business) });
        else setState({ status: "ready", data });
      } catch {
        if (n !== latest.current) return;
        if (!quiet) setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
      }
    },
    [load, code, screen, notFound, business],
  );
  useEffect(() => {
    void run(false);
    if (!everyMs) return;
    const t = window.setInterval(() => void run(true), everyMs);
    return () => window.clearInterval(t);
  }, [run, everyMs]);
  return { state, reload: () => run(false), refresh: () => run(true) };
}

export function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
}

// ------------------------------------------------------------------ rows

export type StationRow = { id: string; name: string; place: string | null; kind: string; archived_at: string | null; created_at: string };
export type KeyRow = { id: string; station_id: string; label: string | null; last_used_at: string | null; revoked_at: string | null; refused_count: number; created_at: string };
export type BadgeRow = { id: string; person_id: string; code: string; archived_at: string | null };
export type ScanRow = {
  scan_id: string; station_id: string; station_name: string; person_id: string | null; person_name: string | null;
  badge_code: string; work_order_id: string | null; work_order_code: string | null; action: string; result: string;
  scanned_at: string; received_at: string; warnings: string[];
};
export type LiveRow = {
  person_id: string; person_name: string | null; work_order_id: string; work_order_code: string | null;
  station_id: string; station_name: string; started_at: string; warnings: string[];
};
export type Person = { user_id: string; full_name: string };

export async function loadStations(): Promise<StationRow[]> {
  return must(await db().from("stations").select("id, name, place, kind, archived_at, created_at").order("name")) ?? [];
}
export async function loadStation(id: string): Promise<StationRow | null> {
  return must(await db().from("stations").select("id, name, place, kind, archived_at, created_at").eq("id", id).maybeSingle());
}
/** Keys: managers only (row rules); others get none. */
export async function loadKeys(stationId?: string): Promise<KeyRow[]> {
  let q = db().from("station_keys").select("id, station_id, label, last_used_at, revoked_at, refused_count, created_at");
  if (stationId) q = q.eq("station_id", stationId);
  return must(await q.order("created_at", { ascending: false })) ?? [];
}
export async function loadBadges(): Promise<BadgeRow[]> {
  return must(await db().from("badges").select("id, person_id, code, archived_at").is("archived_at", null).order("code")) ?? [];
}
export async function loadPeople(): Promise<Person[]> {
  return must(await db().from("foundation_person_name_v1").select("user_id, full_name").order("full_name")) ?? [];
}
const SCAN_COLS = "scan_id, station_id, station_name, person_id, person_name, badge_code, work_order_id, work_order_code, action, result, scanned_at, received_at, warnings";
export async function loadScans(opts: { stationId?: string; workOrderId?: string; limit?: number }): Promise<ScanRow[]> {
  let q = db().from(opts.workOrderId ? "stations_work_order_scans_v1" : "stations_scans_v1").select(SCAN_COLS);
  if (opts.stationId) q = q.eq("station_id", opts.stationId);
  if (opts.workOrderId) q = q.eq("work_order_id", opts.workOrderId);
  return must(await q.order("scanned_at", { ascending: false }).order("received_at", { ascending: false }).limit(opts.limit ?? 50)) ?? [];
}
export async function loadLive(): Promise<LiveRow[]> {
  return must(await db().from("stations_live_v1").select("person_id, person_name, work_order_id, work_order_code, station_id, station_name, started_at, warnings").order("started_at", { ascending: false })) ?? [];
}

type Refusal = { message: string; code?: string } | null;
export async function addStation(name: string, place: string, kind: string): Promise<{ id: string | null; error: Refusal }> {
  const { data, error } = await db().rpc("stations_add_station", { name: name.trim(), place: place.trim() || null, kind });
  return { id: typeof data === "string" ? data : null, error };
}
export async function archiveStation(id: string): Promise<Refusal> {
  return (await db().rpc("stations_archive_station", { station_id: id })).error;
}
/** The key comes back here, once. It is never stored in the app. */
export async function makeKey(stationId: string, label: string): Promise<{ key: string | null; error: Refusal }> {
  const { data, error } = await db().rpc("stations_make_key", { station_id: stationId, label: label.trim() || null });
  const row = Array.isArray(data) ? (data[0] as { device_key?: string } | undefined) : undefined;
  return { key: row?.device_key ?? null, error };
}
export async function revokeKey(id: string): Promise<Refusal> {
  return (await db().rpc("stations_revoke_key", { key_id: id })).error;
}
export async function setBadge(personId: string, code: string): Promise<Refusal> {
  return (await db().rpc("stations_set_badge", { person_id: personId, code })).error;
}
export async function archiveBadge(id: string): Promise<Refusal> {
  return (await db().rpc("stations_archive_badge", { badge_id: id })).error;
}

// ------------------------------------------------------------------ the kiosk (no sign-in)

/** What a kiosk tablet keeps: where its database is and its own key. Never sent anywhere else. */
export type KioskSetup = { apiUrl: string; publicKey: string; deviceKey: string };
export const KIOSK_STORAGE = "hbs-kiosk";

export function loadKioskSetup(): KioskSetup | null {
  try {
    const raw = window.localStorage.getItem(KIOSK_STORAGE);
    const j = raw ? (JSON.parse(raw) as Partial<KioskSetup>) : null;
    return j && j.apiUrl && j.publicKey && j.deviceKey ? (j as KioskSetup) : null;
  } catch {
    return null;
  }
}
export function saveKioskSetup(s: KioskSetup | null): void {
  if (s) window.localStorage.setItem(KIOSK_STORAGE, JSON.stringify(s));
  else window.localStorage.removeItem(KIOSK_STORAGE);
}

/** Self-hosted: the app's own address. Hosted: looked up once by an email of the business. */
export async function kioskAddress(officeEmail: string): Promise<{ apiUrl: string; publicKey: string } | null> {
  if (mode.kind === "self-hosted") return { apiUrl: mode.url, publicKey: mode.key };
  if (mode.kind !== "hosted") return null;
  const found = await directoryLookup(officeEmail);
  return { apiUrl: found.apiUrl, publicKey: found.publicKey };
}

/** The one call a kiosk makes: the same HTTP call as a scan point (firmware/sim/sim.py). */
export async function kioskScan(s: KioskSetup, badge: string, workOrder: string, action: "start" | "stop"): Promise<ScanAnswer> {
  const headers: Record<string, string> = { apikey: s.publicKey, "Content-Type": "application/json" };
  if (!s.publicKey.startsWith("sb_publishable_")) headers.Authorization = `Bearer ${s.publicKey}`;
  try {
    const res = await fetch(`${s.apiUrl}/rest/v1/rpc/stations_scan`, {
      method: "POST",
      headers,
      body: JSON.stringify({ key: s.deviceKey, badge, work_order: workOrder, action, scanned_at: new Date().toISOString() }),
    });
    const j = (await res.json()) as Partial<ScanAnswer> & { message?: string };
    if (!res.ok || typeof j.result !== "string") return { result: "error", message: j.message ?? SCREEN_WORDS.kioskNoAnswer };
    return { result: j.result, message: j.message ?? "", first_name: j.first_name ?? null, warnings: j.warnings ?? [] };
  } catch {
    return { result: "error", message: SCREEN_WORDS.kioskNoAnswer };
  }
}
