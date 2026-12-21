import { MESSAGES } from "@modules/jobs/ui/rules";
import type { SupabaseClient } from "@supabase/supabase-js";
import { deleteByIndex, getAll, getOne, write } from "./idb";
import { shrinkPhoto } from "./photo";

/**
 * The offline store (slice (j), the seam agreed with jobs by mail): what a tablet keeps about the
 * jobs it took out, the work typed on it, and the sync that sends that work back.
 *
 * Rules it keeps (modules/jobs/SPEC.md, "The tablet" and "Decisions"):
 *  - Every item made here (check-in, time entry, part used, note, photo) gets an id made here, so sending the
 *    same check-in twice is applied once by jobs_check_in.
 *  - Photos go first, to job-photos at <client_id>/<job_id>/<id>.jpg; then jobs_check_in.
 *  - A packet's documents (slice 5.4) are fetched from job-documents when it is taken out and kept
 *    with it, so they open with no signal; they go when the job does.
 *  - Local copies are deleted ONLY when the server has answered, in the same write that saves
 *    the answer. A refusal or a lost connection keeps everything, with the same ids.
 *  - Nothing here decides whether work is allowed: the database does. The store only refuses what
 *    can't be sent at all (it says why with jobs' own words, passed in by the screen).
 */

// ------------------------------------------------------------------ shapes

/** Exactly what jobs_check_out returned (kept as is; the screens read it). */
export type Packet = {
  checkout_id: string;
  job_id: string;
  client_id: string;
  user_id: string;
  person_name: string;
  device_id: string;
  work_on: string;
  start_time: string | null;
  expected_minutes: number | null;
  job_number: number;
  description: string;
  due_on: string | null;
  job_type: string;
  certifications: string[];
  customer: string | null;
  customer_contact: string | null;
  customer_phone: string | null;
  site: { name: string | null; street: string | null; city: string | null; province: string | null; postal_code: string | null };
  machine: { name: string | null; make: string | null; model: string | null; serial: string | null } | null;
  checked_out_at: string;
  /** Only when the Parts add-on is on (inventory_packet_parts, slice (k)); absent otherwise. */
  parts?: PacketParts;
  /**
   * Slice 5.3 (jobs_check_out_work_order): the work order taken out, its crew (names only) and
   * whether the shop takes time per person. Absent on a packet from before slice 5.3; jobs_check_out
   * (work order 1, today's call) may carry them too.
   */
  work_order_id?: string;
  work_order_number?: number;
  work_order_title?: string;
  work_order_notes?: string | null;
  crew?: CrewMember[];
  time_per_person?: boolean;
  /** scheduling's sentences, already "Warning: ..." (they never stop the check-out). */
  warnings?: string[];
  /**
   * Slice 5.4: the work order's documents and the whole job's (work_order_id null). The store keeps
   * each file on the tablet (documentsFor, openDocument). Absent on a packet from before 5.4.
   */
  documents?: PacketDocument[];
};

/** One document in a packet (jobs' mail 2026-12-21): the file is in job-documents at storage_path. */
export type PacketDocument = { id: string; kind: string; file_name: string; storage_path: string; work_order_id: string | null };

/** A packet's document, and whether its file is on this tablet now (openable with no signal). */
export type OfflineDocument = PacketDocument & { onTablet: boolean };

/** Someone on the work order besides the supervisor (the packet's crew). */
export type CrewMember = { user_id: string; name: string; role: string };

/** A part on the job when it went out (qty in the part's unit). */
export type AllocatedPart = { item_id: string; part_number: string; name: string; unit: string; qty: number };
/** A part from the business's list, for "Add part". */
export type ListPart = { item_id: string; part_number: string; name: string; unit: string; category: string | null; barcode: string | null };
export type PacketParts = { allocated: AllocatedPart[]; list: ListPart[] };

/** A part used on the job: one line per part, its id made here and kept (jobs_check_in's parts_used). */
export type PartUsed = { id: string; item_id: string; qty: number };

/**
 * Time worked. `user_id` (slice 5.3) is the person the time is for, the supervisor or someone on
 * the crew; absent means the supervisor (jobs_check_in's rule), as every entry before slice 5.3.
 */
export type TimeEntry = { id: string; work_on: string | null; minutes: number; user_id?: string };
export type Note = { id: string; body: string; written_at: string };
export type PhotoInfo = { id: string; taken_at: string; caption: string | null };

/**
 * working: taken out, not finished. waiting: finished, not answered yet. sending: a sync is
 * sending it now. refused: the server said no; the work stays here (problem says why).
 */
export type SyncState = "working" | "waiting" | "sending" | "refused";

export type OfflineJob = {
  checkoutId: string;
  userId: string;
  packet: Packet;
  timeEntries: TimeEntry[];
  /** Absent on a job taken out before slice (l): read it with partsUsedOn(). */
  partsUsed?: PartUsed[];
  notes: Note[];
  photos: PhotoInfo[];
  finished: { checkinId: string; doneOn: string } | null;
  state: SyncState;
  problem: string | null;
  recalled: { on: string; reason: string } | null;
  updatedAt: string;
};

/** The server's answer to a check-in that landed (kept without photos, for the screen). */
export type Answer = {
  checkinId: string;
  checkoutId: string;
  userId: string;
  jobId: string;
  jobNumber: number;
  outcome: "applied" | "needs_review";
  problems: string[];
  answeredAt: string;
};

type StoredPhoto = { id: string; checkoutId: string; blob: Blob };
/** A document's file, per check-out: two work orders out on one tablet may carry the same document. */
type StoredDocument = { key: string; checkoutId: string; documentId: string; blob: Blob };

function documentKey(checkoutId: string, documentId: string): string {
  return `${checkoutId}/${documentId}`;
}

export type OfflineSnapshot = {
  online: boolean;
  jobs: OfflineJob[];
  answers: Answer[];
  unsynced: number;
  syncing: boolean;
  lastSync: string | null;
  ready: boolean;
};

/** A refusal from the database, with its sentence unchanged; or "can't reach" (code NETWORK). */
export class OfflineError extends Error {
  constructor(
    message: string,
    readonly code: string,
  ) {
    super(message);
  }
}

// ------------------------------------------------------------------ the device

const DEVICE_KEY = "hbs.device";

/** One id per browser, made once and kept (jobs_check_out's device_id). */
export function deviceId(): string {
  try {
    const saved = window.localStorage.getItem(DEVICE_KEY);
    if (saved) return saved;
    const made = crypto.randomUUID();
    window.localStorage.setItem(DEVICE_KEY, made);
    return made;
  } catch {
    return "";
  }
}

/** A phone: a touch device whose short side is under 600 px (Q4: tablets check out, phones don't). */
export function isPhone(): boolean {
  const coarse = window.matchMedia("(pointer: coarse)").matches;
  const short = Math.min(window.screen.width, window.screen.height);
  return coarse && short < 600;
}

// ------------------------------------------------------------------ state and listeners

let client: SupabaseClient | null = null;
let me: string | null = null;
let allJobs: OfflineJob[] = [];
let allAnswers: Answer[] = [];
let syncing = false;
let lastSync: string | null = null;
let ready = false;
let snapshot: OfflineSnapshot = makeSnapshot();
const listeners = new Set<() => void>();

function isOnline(): boolean {
  return typeof navigator === "undefined" ? true : navigator.onLine;
}

function hasWork(j: OfflineJob): boolean {
  return (
    j.finished !== null || j.timeEntries.length > 0 || partsUsedOn(j).length > 0 || j.notes.length > 0 || j.photos.length > 0
  );
}

/** The parts marked used on a job ([] for one taken out before parts were carried). */
export function partsUsedOn(j: OfflineJob): PartUsed[] {
  return j.partsUsed ?? [];
}

/**
 * Counts as "not synced" (blocks sign-out): a job still out on this tablet, or one with work the
 * server hasn't answered. A recalled job with nothing typed on it holds nothing: it's back with
 * the office, and only stays here so the screen can say it was recalled (forgotten at sign-out).
 */
function holdsWork(j: OfflineJob): boolean {
  return j.recalled ? hasWork(j) : true;
}

function makeSnapshot(): OfflineSnapshot {
  const jobs = allJobs
    .filter((j) => j.userId === me)
    .sort((a, b) => b.packet.checked_out_at.localeCompare(a.packet.checked_out_at));
  return {
    // Online only with a connection to the database: the device saying "online" isn't enough when
    // the app opened offline because the server didn't answer (X7). Screens reload when it flips.
    online: isOnline() && client !== null,
    jobs,
    answers: allAnswers.filter((a) => a.userId === me).sort((a, b) => b.answeredAt.localeCompare(a.answeredAt)),
    unsynced: jobs.filter(holdsWork).length,
    syncing,
    lastSync,
    ready,
  };
}

function publish(): void {
  snapshot = makeSnapshot();
  listeners.forEach((cb) => cb());
}

export function subscribe(cb: () => void): () => void {
  listeners.add(cb);
  return () => listeners.delete(cb);
}

export function getSnapshot(): OfflineSnapshot {
  return snapshot;
}

/** How many jobs on this device for this person haven't had the server's answer yet. */
export function unsyncedCount(): number {
  return snapshot.unsynced;
}

/**
 * What holds sign-out back (exploratory pass 2026-12-12, E13): `out` jobs are still being worked
 * (taken out, not finished, not recalled); `unsent` hold finished or recalled work the server
 * hasn't answered yet. `online` is what the device says.
 */
export function signOutHold(): { out: number; unsent: number; online: boolean } {
  const held = snapshot.jobs.filter(holdsWork);
  const out = held.filter((j) => !j.recalled && j.finished === null).length;
  return { out, unsent: held.length - out, online: snapshot.online };
}

const urls = new Map<string, string>();

function keepUrl(id: string, blob: Blob): void {
  if (!urls.has(id)) urls.set(id, URL.createObjectURL(blob));
}

function dropUrls(ids: readonly string[]): void {
  for (const id of ids) {
    const url = urls.get(id);
    if (url) URL.revokeObjectURL(url);
    urls.delete(id);
  }
}

async function reload(): Promise<void> {
  allJobs = await getAll<OfflineJob>("jobs");
  allAnswers = await getAll<Answer>("answers");
  for (const p of await getAll<StoredPhoto>("photos")) keepUrl(p.id, p.blob);
  for (const d of await getAll<StoredDocument>("documents")) keepUrl(d.key, d.blob);
  ready = true;
  publish();
}

let started = false;
/** Called once by the app: read what's on the device, and sync whenever the signal comes back. */
export function startOfflineStore(): void {
  if (started || typeof window === "undefined") return;
  started = true;
  void reload().catch(() => {
    ready = true;
    publish();
  });
  window.addEventListener("online", () => {
    publish();
    void syncNow();
  });
  window.addEventListener("offline", publish);
  // Another tab of the app changed the store.
  window.addEventListener("storage", (e) => {
    if (e.key === "hbs.offline-changed") void reload();
  });
  // While anything is waiting, try again every 30 s (a sync that failed half-way, say).
  window.setInterval(() => {
    if (isOnline() && client && snapshot.jobs.some((j) => j.state === "waiting")) void syncNow();
  }, 30_000);
}

/**
 * The session tells the store who is signed in and, when online, the database connection. With
 * a connection the store syncs at once (the app opening, or the signal coming back).
 */
export function setConnection(next: SupabaseClient | null, userId: string | null): void {
  const changed = next !== client || userId !== me;
  client = next;
  me = userId;
  if (!changed) return;
  publish();
  if (client && me) void syncNow();
}

function tellOtherTabs(): void {
  try {
    window.localStorage.setItem("hbs.offline-changed", String(Date.now()));
  } catch {
    // no storage: other tabs reload when they next open
  }
}

async function saveJob(job: OfflineJob): Promise<void> {
  const next = { ...job, updatedAt: new Date().toISOString() };
  await write(["jobs"], (tx) => tx.objectStore("jobs").put(next));
  allJobs = [...allJobs.filter((j) => j.checkoutId !== next.checkoutId), next];
  publish();
  tellOtherTabs();
}

function mine(checkoutId: string): OfflineJob {
  const job = allJobs.find((j) => j.checkoutId === checkoutId && j.userId === me);
  if (!job) throw new OfflineError("This job isn't on this tablet.", "OFFLINE-NO-JOB");
  return job;
}

function editable(checkoutId: string): OfflineJob {
  const job = mine(checkoutId);
  if (job.finished) throw new OfflineError("This job is finished on this tablet.", "OFFLINE-FINISHED");
  return job;
}

// ------------------------------------------------------------------ what the screens call

function networkFailure(e: unknown): boolean {
  if (e instanceof TypeError) return true;
  if (!e || typeof e !== "object") return false;
  const { code, message } = e as { code?: unknown; message?: unknown };
  return (code === undefined || code === "") && typeof message === "string" && /fetch|network|abort|load failed/i.test(message);
}

function asOfflineError(e: unknown): OfflineError {
  if (networkFailure(e)) return new OfflineError("We can't reach the server. Check your connection and try again.", "NETWORK");
  const { code, message } = (e ?? {}) as { code?: unknown; message?: unknown };
  return new OfflineError(typeof message === "string" ? message : String(e), typeof code === "string" ? code : "UNKNOWN");
}

/** Take a job out onto this tablet (jobs_check_out: its work order 1). The database's refusal comes back unchanged. */
export async function takeOut(jobId: string): Promise<OfflineJob> {
  return keepPacket("jobs_check_out", { job_id: jobId, device_id: deviceId() });
}

/**
 * Take one work order out onto this tablet (slice 5.3, jobs_check_out_work_order). Only its
 * supervisor can; two work orders of one job can be out on two tablets at once. The database's
 * refusal comes back unchanged ("Only the supervisor of this work order can take it out.", ...).
 * Kept by its check-out like a job, so time, parts, notes, photos, finish and sync work the same.
 */
export async function takeOutWorkOrder(workOrderId: string): Promise<OfflineJob> {
  return keepPacket("jobs_check_out_work_order", { work_order_id: workOrderId, device_id: deviceId() });
}

async function keepPacket(fn: string, args: Record<string, string>): Promise<OfflineJob> {
  if (!client || !me) throw new OfflineError("We can't reach the server. Check your connection and try again.", "NETWORK");
  let packet: Packet;
  try {
    const { data, error } = await client.rpc(fn, args);
    if (error) throw error;
    packet = data as Packet;
  } catch (e) {
    throw asOfflineError(e);
  }
  const job: OfflineJob = {
    checkoutId: packet.checkout_id,
    userId: packet.user_id,
    packet,
    timeEntries: [],
    partsUsed: [],
    notes: [],
    photos: [],
    finished: null,
    state: "working",
    problem: null,
    recalled: null,
    updatedAt: new Date().toISOString(),
  };
  await saveJob(job);
  // Its documents' files, while there's signal. One that doesn't come now is tried again at the
  // next sync, and openDocument fetches it if asked with signal: never a reason to refuse the packet.
  await fetchDocuments(job).catch(() => undefined);
  return job;
}

// ------------------------------------------------------------------ documents (slice 5.4)

/** jobs' words (Documents.tsx) for a file that isn't on the tablet, asked for with no signal. */
export const DOCUMENT_NO_SIGNAL = "This document can't be opened without signal yet. Try again when you have signal.";

/** Fetch and keep every document of this check-out not on the tablet yet. Stops at the first failure. */
async function fetchDocuments(job: OfflineJob): Promise<void> {
  for (const d of job.packet.documents ?? []) {
    if (urls.has(documentKey(job.checkoutId, d.id))) continue;
    await fetchDocument(job, d);
  }
}

async function fetchDocument(job: OfflineJob, d: PacketDocument): Promise<string> {
  const db = client;
  if (!db || !isOnline()) throw new OfflineError(DOCUMENT_NO_SIGNAL, "OFFLINE-DOCUMENT");
  let blob: Blob;
  try {
    const { data, error } = await db.storage.from("job-documents").download(d.storage_path);
    if (error || !data) throw error ?? new Error("no file");
    blob = data;
  } catch (e) {
    const err = asOfflineError(e);
    throw err.code === "NETWORK" ? new OfflineError(DOCUMENT_NO_SIGNAL, "OFFLINE-DOCUMENT") : err;
  }
  const key = documentKey(job.checkoutId, d.id);
  // The job may have synced and gone while the file came: keep nothing for a job no longer here.
  if (!allJobs.some((j) => j.checkoutId === job.checkoutId)) return URL.createObjectURL(blob);
  await write(["documents"], (tx) => tx.objectStore("documents").put({ key, checkoutId: job.checkoutId, documentId: d.id, blob } satisfies StoredDocument));
  keepUrl(key, blob);
  publish();
  return urls.get(key) ?? "";
}

/** The documents of a job on this tablet ([] if it isn't here), each saying whether its file is kept. */
export function documentsFor(checkoutId: string): OfflineDocument[] {
  const job = allJobs.find((j) => j.checkoutId === checkoutId && j.userId === me);
  return (job?.packet.documents ?? []).map((d) => ({ ...d, onTablet: urls.has(documentKey(checkoutId, d.id)) }));
}

/**
 * An address to show the document from. Kept on the tablet: at once, signal or not. Not kept yet:
 * fetched now with signal (and kept); with no signal, OfflineError with DOCUMENT_NO_SIGNAL.
 */
export async function openDocument(checkoutId: string, documentId: string): Promise<string> {
  const job = mine(checkoutId);
  const d = (job.packet.documents ?? []).find((x) => x.id === documentId);
  if (!d) throw new OfflineError("This document isn't on this work order.", "OFFLINE-NO-DOCUMENT");
  return urls.get(documentKey(checkoutId, documentId)) ?? fetchDocument(job, d);
}

function documentKeys(job: OfflineJob): string[] {
  return (job.packet.documents ?? []).map((d) => documentKey(job.checkoutId, d.id));
}

/**
 * Time worked. `workOn` null means "the done day" (jobs_check_in uses the done day then).
 * `userId` (slice 5.3) is who the time is for; null means the supervisor (the one line to send when
 * the packet says time_per_person is false). Someone not on the work order isn't refused here:
 * jobs_check_in saves it as needs review with jobs' sentence, so the time is never lost.
 */
export async function addTime(checkoutId: string, minutes: number, workOn: string | null = null, userId: string | null = null): Promise<void> {
  const job = editable(checkoutId);
  // jobs_check_in would refuse the whole check-in for it; jobs' own sentence.
  if (!Number.isInteger(minutes) || minutes <= 0) throw new OfflineError(MESSAGES.minutesOver0, "OFFLINE-MINUTES");
  const entry: TimeEntry = { id: crypto.randomUUID(), work_on: workOn, minutes, ...(userId ? { user_id: userId } : {}) };
  await saveJob({ ...job, timeEntries: [...job.timeEntries, entry] });
}

/**
 * Mark a part used: `qty` in the part's unit, the whole amount used on this job (setting it again
 * replaces it; the line keeps its id). Only what inventory_apply_checkin would refuse for the whole
 * check-in is refused here, in inventory's own words, so the work never gets stuck on the tablet:
 * a part not on this job's packet, 0 or less, or part of a unit for an `each` part.
 */
export async function setPartUsed(checkoutId: string, itemId: string, qty: number): Promise<void> {
  const job = editable(checkoutId);
  const parts = job.packet.parts;
  if (!parts) throw new OfflineError("Parts isn't turned on for this business.", "OFFLINE-PARTS-OFF");
  const part = parts.list.find((p) => p.item_id === itemId) ?? parts.allocated.find((p) => p.item_id === itemId);
  if (!part) throw new OfflineError("That part isn't in this business.", "OFFLINE-PART");
  if (!Number.isFinite(qty) || qty <= 0) throw new OfflineError("Enter more than 0.", "OFFLINE-PART-QTY");
  if (part.unit === "each" && !Number.isInteger(qty)) {
    throw new OfflineError(`${part.part_number} is counted in whole units.`, "OFFLINE-PART-QTY");
  }
  const lines = partsUsedOn(job);
  const had = lines.find((l) => l.item_id === itemId);
  const line: PartUsed = { id: had?.id ?? crypto.randomUUID(), item_id: itemId, qty };
  await saveJob({ ...job, partsUsed: had ? lines.map((l) => (l.item_id === itemId ? line : l)) : [...lines, line] });
}

/** Unmark a part (nothing used after all). Nothing to do if it wasn't marked. */
export async function clearPartUsed(checkoutId: string, itemId: string): Promise<void> {
  const job = editable(checkoutId);
  const lines = partsUsedOn(job);
  if (!lines.some((l) => l.item_id === itemId)) return;
  await saveJob({ ...job, partsUsed: lines.filter((l) => l.item_id !== itemId) });
}

export async function addNote(checkoutId: string, body: string): Promise<void> {
  const job = editable(checkoutId);
  if (!body.trim()) throw new OfflineError(MESSAGES.noteEmpty, "OFFLINE-NOTE");
  await saveJob({
    ...job,
    notes: [...job.notes, { id: crypto.randomUUID(), body: body.trim(), written_at: new Date().toISOString() }],
  });
}

/** Shrinks the photo (long side 2000 px, JPEG), then saves it with the job in one write. */
export async function addPhoto(checkoutId: string, file: Blob, caption: string | null = null): Promise<string> {
  editable(checkoutId);
  const blob = await shrinkPhoto(file);
  const job = editable(checkoutId);
  const id = crypto.randomUUID();
  const next: OfflineJob = {
    ...job,
    photos: [...job.photos, { id, taken_at: new Date().toISOString(), caption: caption?.trim() || null }],
    updatedAt: new Date().toISOString(),
  };
  await write(["jobs", "photos"], (tx) => {
    tx.objectStore("photos").put({ id, checkoutId, blob } satisfies StoredPhoto);
    tx.objectStore("jobs").put(next);
  });
  keepUrl(id, blob);
  allJobs = [...allJobs.filter((j) => j.checkoutId !== checkoutId), next];
  publish();
  tellOtherTabs();
  return id;
}

/**
 * An address the screen can show a saved photo from ("" if it isn't on this tablet). Ready at
 * once: the store makes one for every photo when it reads the device and when a photo is added.
 */
export function photoUrl(checkoutId: string, photoId: string): string {
  const job = allJobs.find((j) => j.checkoutId === checkoutId && j.userId === me);
  if (!job?.photos.some((p) => p.id === photoId)) return "";
  return urls.get(photoId) ?? "";
}

/** Finish the job with its done day. The check-in id is made now and never changes. */
export async function finish(checkoutId: string, doneOn: string): Promise<void> {
  const job = editable(checkoutId);
  await saveJob({ ...job, finished: { checkinId: crypto.randomUUID(), doneOn }, state: "waiting", problem: null });
  void syncNow();
}

// ------------------------------------------------------------------ sync

let running: Promise<void> | null = null;

/** Send every finished job that's waiting. Safe to call any time, as often as you like. */
export function syncNow(): Promise<void> {
  running ??= (async () => {
    try {
      const go = () => syncAll();
      // One sync at a time across every tab of the app on this device.
      if (typeof navigator !== "undefined" && "locks" in navigator) {
        await navigator.locks.request("hbs-offline-sync", go);
      } else {
        await go();
      }
    } finally {
      running = null;
    }
  })();
  return running;
}

async function syncAll(): Promise<void> {
  if (!client || !me || !isOnline()) return;
  await reload();
  // Recalls first, so work typed on a job the office took back goes in this same sync (X4).
  await checkRecalls();
  await sendRecalledWork();
  // Documents that didn't come at check-out (slice 5.4): try again for jobs still being worked.
  for (const j of allJobs.filter((x) => x.userId === me && !x.finished && !x.recalled)) await fetchDocuments(j).catch(() => undefined);
  const todo = allJobs.filter((j) => j.userId === me && j.finished && (j.state === "waiting" || j.state === "sending"));
  if (todo.length === 0) return;
  syncing = true;
  publish();
  try {
    for (const job of todo) {
      const reached = await sendOne(job);
      if (!reached) break; // no signal: stop, everything stays for the next try
    }
  } finally {
    syncing = false;
    publish();
  }
}

function photoPath(job: OfflineJob, photoId: string): string {
  return `${job.packet.client_id}/${job.packet.job_id}/${photoId}.jpg`;
}

function alreadyThere(e: unknown): boolean {
  const { statusCode, message, error } = (e ?? {}) as { statusCode?: unknown; message?: unknown; error?: unknown };
  return String(statusCode) === "409" || /already exists|duplicate/i.test(`${String(message)} ${String(error)}`);
}

/** Returns false when the server couldn't be reached (stop syncing for now). */
async function sendOne(job: OfflineJob): Promise<boolean> {
  const db = client;
  if (!db || !job.finished) return true;
  await saveJob({ ...job, state: "sending" });

  // 1. Photos first. One already uploaded by an earlier try counts as uploaded.
  for (const p of job.photos) {
    const stored = await getOne<StoredPhoto>("photos", p.id);
    if (!stored) continue; // jobs_check_in will say which photo is missing
    try {
      const { error } = await db.storage
        .from("job-photos")
        .upload(photoPath(job, p.id), stored.blob, { contentType: "image/jpeg", upsert: false });
      if (error && !alreadyThere(error)) throw error;
    } catch (e) {
      const err = asOfflineError(e);
      await saveJob({ ...job, state: "waiting", problem: err.code === "NETWORK" ? job.problem : null });
      return err.code !== "NETWORK";
    }
  }

  // 2. The check-in, one transaction on the server. Same id on every try.
  const body = {
    id: job.finished.checkinId,
    client_id: job.packet.client_id,
    user_id: job.userId,
    checkout_id: job.checkoutId,
    done_on: job.finished.doneOn,
    // A line without a day takes the done day; without a person, the supervisor (jobs_check_in).
    time_entries: job.timeEntries.map((t) => ({
      id: t.id,
      minutes: t.minutes,
      ...(t.work_on ? { work_on: t.work_on } : {}),
      ...(t.user_id ? { user_id: t.user_id } : {}),
    })),
    notes: job.notes,
    photos: job.photos,
    // Only with the add-on on (jobs_check_in passes them to inventory in its one transaction).
    ...(job.packet.parts ? { parts_used: partsUsedOn(job) } : {}),
  };
  let answer: { checkin_id: string; outcome: "applied" | "needs_review"; problems: string[] };
  try {
    const { data, error } = await db.rpc("jobs_check_in", { checkin: body });
    if (error) throw error;
    answer = data as typeof answer;
  } catch (e) {
    const err = asOfflineError(e);
    if (err.code === "NETWORK") {
      await saveJob({ ...job, state: "waiting" });
      return false;
    }
    // P0002: a photo isn't in storage yet; it tries again. Anything else: kept here, flagged.
    await saveJob({ ...job, state: err.code === "P0002" ? "waiting" : "refused", problem: err.message });
    return true;
  }

  // 3. The answer arrived: save it and delete the local copies in ONE write.
  const saved: Answer = {
    checkinId: answer.checkin_id,
    checkoutId: job.checkoutId,
    userId: job.userId,
    jobId: job.packet.job_id,
    jobNumber: job.packet.job_number,
    outcome: answer.outcome,
    problems: answer.problems ?? [],
    answeredAt: new Date().toISOString(),
  };
  await write(["jobs", "photos", "answers", "documents"], (tx) => {
    tx.objectStore("answers").put(saved);
    tx.objectStore("jobs").delete(job.checkoutId);
    deleteByIndex(tx, "photos", "byCheckout", job.checkoutId);
    deleteByIndex(tx, "documents", "byCheckout", job.checkoutId);
  });
  dropUrls([...job.photos.map((p) => p.id), ...documentKeys(job)]);
  allJobs = allJobs.filter((j) => j.checkoutId !== job.checkoutId);
  allAnswers = [...allAnswers.filter((a) => a.checkinId !== saved.checkinId), saved];
  lastSync = saved.answeredAt;
  publish();
  tellOtherTabs();
  return true;
}

/**
 * Recall: a job the office recalled shows "Recalled by the office: <reason>" at the next sync.
 * Reads jobs' view of this person's own check-outs (agreed with jobs by mail). Work already typed
 * on it is sent at once by sendRecalledWork (it lands as needs review). If the view can't be read
 * the check is skipped; a check-in still lands as needs review with the recall sentence.
 */
async function checkRecalls(): Promise<void> {
  const db = client;
  const open = allJobs.filter((j) => j.userId === me && !j.recalled);
  if (!db || open.length === 0) return;
  // A work order taken out by itself (slice 5.3) is read from jobs' per-work-order view; a job
  // taken out with jobs_check_out from today's view, exactly as before.
  const byView = new Map<string, string[]>();
  for (const j of open) {
    const view = j.packet.work_order_id ? WORK_ORDER_RECALL_VIEW : RECALL_VIEW;
    byView.set(view, [...(byView.get(view) ?? []), j.checkoutId]);
  }
  const rows: { checkout_id: string; state: string; recalled_on: string | null; recall_reason: string | null }[] = [];
  let read = false;
  for (const [view, ids] of byView) {
    const { data, error } = await db.from(view).select("checkout_id, state, recalled_on, recall_reason").in("checkout_id", ids);
    if (error || !data) continue;
    read = true;
    rows.push(...(data as typeof rows));
  }
  if (!read) return;
  lastSync = new Date().toISOString();
  for (const row of rows) {
    if (row.state !== "recalled") continue;
    const job = allJobs.find((j) => j.checkoutId === row.checkout_id);
    if (!job) continue;
    await saveJob({ ...job, recalled: { on: row.recalled_on ?? "", reason: row.recall_reason ?? "" } });
  }
  publish();
}

/**
 * Work typed on a recalled job is sent by itself (X4, explore pass 2026-12-18): the job is back with
 * the office, so nobody can finish it here, and before this it sat "not synced" for ever and
 * blocked sign-out. It goes as a check-in with today's date (this device's); jobs_check_in saves
 * it as needs review because the check-out was recalled, and leaves the job as it is. Work from
 * the tablet is never thrown away (jobs SPEC). A job already finished here is sent as it is.
 */
async function sendRecalledWork(): Promise<void> {
  const held = allJobs.filter((j) => j.userId === me && j.recalled && !j.finished && hasWork(j));
  for (const job of held) {
    await saveJob({ ...job, finished: { checkinId: crypto.randomUUID(), doneOn: deviceToday() }, state: "waiting", problem: null });
  }
}

/** Today on this device's clock, as YYYY-MM-DD. */
function deviceToday(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

/** jobs' view of the signed-in person's own check-outs and their state (name agreed by mail). */
export const RECALL_VIEW = "jobs_my_checkout_state_v1";
/** The same per work order (slice 5.3, jobs' mail 2026-12-20): for packets with a work_order_id. */
export const WORK_ORDER_RECALL_VIEW = "jobs_my_work_order_checkout_state_v1";

/**
 * At sign-out (only allowed when nothing holds work): forget the answers kept for the screen and
 * any recalled job with nothing typed on it.
 */
export async function clearAnswers(): Promise<void> {
  const ids = allAnswers.filter((a) => a.userId === me).map((a) => a.checkinId);
  const empty = allJobs.filter((j) => j.userId === me && !holdsWork(j)).map((j) => j.checkoutId);
  await write(["answers", "jobs", "documents"], (tx) => {
    ids.forEach((id) => tx.objectStore("answers").delete(id));
    empty.forEach((id) => tx.objectStore("jobs").delete(id));
    empty.forEach((id) => deleteByIndex(tx, "documents", "byCheckout", id));
  });
  dropUrls(allJobs.filter((j) => empty.includes(j.checkoutId)).flatMap(documentKeys));
  allAnswers = allAnswers.filter((a) => a.userId !== me);
  allJobs = allJobs.filter((j) => !empty.includes(j.checkoutId));
  publish();
}
