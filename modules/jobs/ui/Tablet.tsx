import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { addNote, addPhoto, addTime, finish, isPhone, partsUsedOn, photoUrl, setPartUsed, clearPartUsed, syncNow, takeOut, takeOutWorkOrder, useOffline, type OfflineJob } from "@/lib/offline";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { dateWords, db, loadCheckedInWorkOrder, loadNames, loadWorkOrdersOn, must, saveError, useBusiness, useMyId } from "./data";
import { TabletDocuments, type PacketDocument } from "./Documents";
import { Note, WarningBox } from "./parts";
import { paths } from "./paths";
import { TabletPartsTab } from "./TabletParts";
import {
  bannerWords,
  checkAddNote,
  checkAddTime,
  checkInAnswerWords,
  checkFinish,
  checkPhoto,
  finishTitle,
  type CheckedInWorkOrder,
  dayLimitWords,
  overDay,
  FIELD_WORDS,
  isDatabaseMessage,
  minutesToWords,
  recalledWords,
  knownSchedule,
  offlineMyJobsWords,
  todayIn,
} from "./rules";

/**
 * The field screens (SPEC Phase 2 "The tablet"; seam with shell agreed by mail 2026-12-07). They
 * read and write only shell's offline store (@/lib/offline), so they work with no signal: My jobs
 * (/m/jobs/tablet) and the job on the tablet (/m/jobs/tablet/:checkoutId). Online, My jobs also
 * lists the jobs scheduled for me that can be taken out (scheduling_assignment_v1).
 * Every field screen shows the offline banner at the top (GUI_Standards §10: "Field screens
 * always show sync status").
 *
 * Slice 5.3 (work orders on): My jobs lists my scheduled work orders, one row each ("Job 1361 ·
 * WO 4 Rig and move · Supervisor", from scheduling_work_order_v1); only the supervisor sees Take out
 * (takeOutWorkOrder). The work order screen adds the crew's names, and with "Time per person" on
 * one Hours and Minutes row per person. Since explore #10 (2026-12-27), on a job with more than one
 * work order, every work order's screen (work order 1 too) names the work order ("Job 1347, work
 * order 1", "Finish work order 1 of job 1347?", "Work order 1 is checked in. 2 more on this job.").
 * A job with one work order, and work orders off: the job's words, as before.
 */

/** The shop's time zone, saved when online so the tablet knows the shop's today with no signal. */
const ZONE_KEY = "hbs.jobs.timeZone";
function savedZone(): string | null {
  try {
    return window.localStorage.getItem(ZONE_KEY);
  } catch {
    return null;
  }
}
function saveZone(z: string) {
  try {
    window.localStorage.setItem(ZONE_KEY, z);
  } catch {
    // Private mode: the tablet falls back to its own clock's date.
  }
}
/**
 * Second exploratory pass #13: the scheduled jobs (or work orders) My jobs last saw online, for the
 * person signed in, so with no signal the tablet still shows them (greyed, no Take out).
 */
const SCHEDULE_KEY = "hbs.jobs.mySchedule";
function savedSchedule(): string | null {
  try {
    return window.localStorage.getItem(SCHEDULE_KEY);
  } catch {
    return null;
  }
}
function saveSchedule(userId: string, scheduled: unknown[] | null, work: unknown[] | null) {
  try {
    window.localStorage.setItem(SCHEDULE_KEY, JSON.stringify({ userId, scheduled, work }));
  } catch {
    // Private mode: offline, My jobs just says to connect.
  }
}
function shopToday(): string {
  const z = savedZone();
  if (z) return todayIn(z);
  return todayIn(Intl.DateTimeFormat().resolvedOptions().timeZone);
}

// ---------------------------------------------------------------- the offline banner

export function OfflineBanner() {
  const s = useOffline();
  const [busy, setBusy] = useState(false);
  const sync = async () => {
    if (busy) return;
    setBusy(true);
    try {
      await syncNow();
    } finally {
      setBusy(false);
    }
  };
  return (
    <div
      role="status"
      data-testid="offline-banner"
      data-online={s.online ? "yes" : "no"}
      className="flex flex-wrap items-center justify-between gap-3 rounded-card border border-border bg-surface px-4 py-2 text-body text-text"
    >
      <span>{bannerWords(s)}</span>
      {s.online && s.unsynced > 0 && !s.syncing ? (
        <Button variant="neutral" onClick={() => void sync()} disabled={busy}>
          Sync now
        </Button>
      ) : null}
    </div>
  );
}

function localBadge(j: OfflineJob) {
  if (j.recalled) return <StatusBadge tone="danger" label="Recalled" />;
  if (j.state === "refused") return <StatusBadge tone="danger" label="Not synced" />;
  if (j.finished) return <StatusBadge tone="todo" label="Finished" />;
  return <StatusBadge tone="todo" label="Out" />;
}

/** What the tablet says about a job's last answer from the server, if anything. */
function localLine(j: OfflineJob): string | null {
  if (j.recalled) return recalledWords(j.recalled.reason);
  if (j.state === "refused" && j.problem) return j.problem;
  return null;
}

// ---------------------------------------------------------------- My jobs

type Scheduled = { job_id: string; job_number: number; work_on: string; job_type_name: string | null; customer: string };
/** Slice 5.3: one of my scheduled work orders (I'm its supervisor or on its crew). */
type ScheduledWork = { work_order_id: string; job_id: string; job_number: number; number: number; title: string; work_on: string; customer: string; supervisor: boolean };

/** "Job 1361 · WO 4 Rig and move" (no title: "Job 1361 · WO 4"). */
export function workOrderLine(jobNumber: number, number: number, title: string | null | undefined): string {
  return [`Job ${jobNumber}`, [`WO ${number}`, title?.trim()].filter(Boolean).join(" ")].join(" · ");
}


export function MyJobs() {
  const offline = useOffline();
  const myId = useMyId();
  const business = useBusiness();
  const navigate = useNavigate();
  const phone = isPhone();
  const [scheduled, setScheduled] = useState<Scheduled[] | null>(null);
  const [work, setWork] = useState<ScheduledWork[] | null>(null);
  const [loadError, setLoadError] = useState<AppError | null>(null);
  const [taking, setTaking] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);

  const load = useCallback(async () => {
    if (!offline.online || !myId) {
      const known = myId ? knownSchedule<Scheduled, ScheduledWork>(savedSchedule(), myId) : null;
      setScheduled(known?.scheduled ?? null);
      setWork(known?.work ?? null);
      return;
    }
    setLoadError(null);
    try {
      const [a, names, zone, workOrdersOn] = await Promise.all([
        db()
          .from("scheduling_assignment_v1")
          .select("job_id, job_number, work_on, job_type_name, customer_id, job_status, user_id")
          .eq("user_id", myId)
          .eq("job_status", "scheduled")
          .order("work_on"),
        loadNames(),
        db().from("foundation_client_v1").select("time_zone").maybeSingle(),
        loadWorkOrdersOn(),
      ]);
      const z = (must(zone) as { time_zone: string } | null)?.time_zone;
      if (z) saveZone(z);
      const customer = (id: string) => names.customers.find((c) => c.id === id)?.name ?? "";
      if (workOrdersOn) {
        const w = await db()
          .from("scheduling_work_order_v1")
          .select("work_order_id, job_id, job_number, number, title, work_on, customer_id, supervisor_id, crew_ids, status, checked_out")
          .eq("status", "scheduled")
          .eq("checked_out", false)
          .or(`supervisor_id.eq.${myId},crew_ids.cs.{${myId}}`)
          .order("work_on")
          .order("job_number")
          .order("number");
        const rows = (must(w) ?? []) as { work_order_id: string; job_id: string; job_number: number; number: number; title: string | null; work_on: string; customer_id: string; supervisor_id: string | null }[];
        const mine: ScheduledWork[] = rows.map((r) => ({
          work_order_id: r.work_order_id,
          job_id: r.job_id,
          job_number: r.job_number,
          number: r.number,
          title: r.title ?? "",
          work_on: r.work_on,
          customer: customer(r.customer_id),
          supervisor: r.supervisor_id === myId,
        }));
        setWork(mine);
        setScheduled([]);
        saveSchedule(myId, [], mine);
        return;
      }
      setWork(null);
      const rows = (must(a) ?? []) as { job_id: string; job_number: number; work_on: string; job_type_name: string | null; customer_id: string }[];
      const mine: Scheduled[] = rows.map((r) => ({
        job_id: r.job_id,
        job_number: r.job_number,
        work_on: r.work_on,
        job_type_name: r.job_type_name,
        customer: names.customers.find((c) => c.id === r.customer_id)?.name ?? "",
      }));
      setScheduled(mine);
      saveSchedule(myId, mine, null);
    } catch {
      setLoadError(makeError(CANT_REACH_MESSAGE, "MY-JOBS-LOAD", "My jobs", business));
    }
  }, [offline.online, myId, business]);
  useEffect(() => {
    void load();
  }, [load]);

  const out = new Set(offline.jobs.map((j) => j.packet.job_id));
  const ready = (scheduled ?? []).filter((s) => !out.has(s.job_id));
  // Slice 5.3: a work order on this tablet (or work order 1 of a job taken out the old way) isn't offered again.
  const outWork = new Set(offline.jobs.map((j) => j.packet.work_order_id).filter(Boolean));
  const oldWay = new Set(offline.jobs.filter((j) => !j.packet.work_order_id).map((j) => j.packet.job_id));
  const readyWork = (work ?? []).filter((w) => !outWork.has(w.work_order_id) && !(w.number === 1 && oldWay.has(w.job_id)));

  const take = async (id: string, workOrder = false) => {
    if (taking) return;
    setTaking(id);
    setError(null);
    try {
      const j = workOrder ? await takeOutWorkOrder(id) : await takeOut(id);
      void navigate(paths.tabletJob(j.checkoutId));
    } catch (e) {
      // The store's OfflineError: the database's sentence and code, or code "NETWORK".
      const err = e as { message?: string; code?: string };
      setError(
        err.code === "NETWORK" || !err.message
          ? makeError(CANT_REACH_MESSAGE, "TAKE-OUT-NETWORK", "My jobs", business)
          : saveError({ message: err.message, code: err.code }, workOrder ? "work order" : "job", "TAKE-OUT", "My jobs", business),
      );
      void load();
    } finally {
      setTaking(null);
    }
  };

  const tabletLink = (j: OfflineJob) => (
    <Link to={paths.tabletJob(j.checkoutId)} className="text-text underline underline-offset-4">
      {j.packet.work_order_id ? workOrderLine(j.packet.job_number, j.packet.work_order_number ?? 1, j.packet.work_order_title) : `Job ${j.packet.job_number}`}
    </Link>
  );
  // #13: offline, what it knows is shown greyed, with no Take out (taking out needs a signal).
  const known = !offline.online;
  const takeWorkButton = (w: ScheduledWork) =>
    phone || !w.supervisor || known ? null : (
      <Button variant="neutral" onClick={() => void take(w.work_order_id, true)} disabled={!!taking}>
        {taking === w.work_order_id ? "Taking out…" : "Take out"}
      </Button>
    );
  const workTitle = (w: ScheduledWork) => (
    <span className={known ? "text-text-muted" : undefined}>
      {known ? (
        <>Job {w.job_number}</>
      ) : (
        <Link to={paths.job(w.job_id)} className="text-text underline underline-offset-4">
          Job {w.job_number}
        </Link>
      )}
      {" · "}
      {workOrderLine(w.job_number, w.number, w.title).split(" · ").slice(1).join(" · ")}
      {" · "}
      {w.supervisor ? "Supervisor" : "Crew"}
    </span>
  );
  const takeButton = (s: Scheduled) =>
    phone || known ? null : (
      <Button variant="neutral" onClick={() => void take(s.job_id)} disabled={!!taking}>
        {taking === s.job_id ? "Taking out…" : "Take out"}
      </Button>
    );
  // Offline the job page can't load, so the job is plain (greyed) text, not a link.
  const jobLink = (s: Scheduled) =>
    known ? (
      <span className="text-text-muted">Job {s.job_number}</span>
    ) : (
      <Link to={paths.job(s.job_id)} className="text-text underline underline-offset-4">
        Job {s.job_number}
      </Link>
    );
  const facts = (customer: string | null, day: string) => [customer, dateWords(day)].filter(Boolean).join(" · ");
  const nothing = offline.ready && offline.jobs.length === 0 && ready.length === 0 && readyWork.length === 0;
  const offlineWords = known ? offlineMyJobsWords(ready.length + readyWork.length) : null;
  const scheduledBadge = <StatusBadge tone={known ? "neutral" : "todo"} label="Scheduled" />;
  const greyed = known ? "text-text-muted" : undefined;

  return (
    <div className="flex flex-col gap-4">
      <OfflineBanner />
      <ListPage
        title="My jobs"
        testId="screen-my-jobs"
        intro={
          phone || (offlineWords && !nothing) ? (
            <span className="flex flex-col gap-2">
              {phone ? <span data-testid="use-tablet">{FIELD_WORDS.useTablet}</span> : null}
              {offlineWords && !nothing ? <span data-testid="my-jobs-offline">{offlineWords}</span> : null}
            </span>
          ) : undefined
        }
        search={
          error || loadError ? (
            <div className="flex flex-col gap-3">
              {error ? <ErrorBox error={error} /> : null}
              {loadError ? <ErrorBox error={loadError} /> : null}
            </div>
          ) : undefined
        }
        empty={nothing ? <Note testId="my-jobs-empty">{offlineWords ?? "No jobs to take out."}</Note> : undefined}
        table={
          <ListTable head={["Job", "Status", "Customer", "Day", ""]}>
            {offline.jobs.map((j) => (
              <tr key={j.checkoutId} data-testid="tablet-job-row">
                <ListCell>{tabletLink(j)}</ListCell>
                <ListCell>{localBadge(j)}</ListCell>
                <ListCell>{j.packet.customer ?? ""}</ListCell>
                <ListCell>{dateWords(j.packet.work_on)}</ListCell>
                <ListCell>{localLine(j) ?? ""}</ListCell>
              </tr>
            ))}
            {ready.map((s) => (
              <tr key={s.job_id} data-testid="scheduled-job-row" className={greyed}>
                <ListCell>{jobLink(s)}</ListCell>
                <ListCell>
                  {scheduledBadge}
                </ListCell>
                <ListCell>{s.customer}</ListCell>
                <ListCell>{dateWords(s.work_on)}</ListCell>
                <ListCell>{takeButton(s)}</ListCell>
              </tr>
            ))}
            {readyWork.map((w) => (
              <tr key={w.work_order_id} data-testid="scheduled-job-row" className={greyed}>
                <ListCell>{workTitle(w)}</ListCell>
                <ListCell>
                  {scheduledBadge}
                </ListCell>
                <ListCell>{w.customer}</ListCell>
                <ListCell>{dateWords(w.work_on)}</ListCell>
                <ListCell>{takeWorkButton(w)}</ListCell>
              </tr>
            ))}
          </ListTable>
        }
        cards={
          <ListCards>
            {offline.jobs.map((j) => (
              <ListCard
                key={j.checkoutId}
                testId="tablet-job-card"
                title={tabletLink(j)}
                badge={localBadge(j)}
                facts={[facts(j.packet.customer, j.packet.work_on), localLine(j)].filter(Boolean).join(" · ")}
              />
            ))}
            {ready.map((s) => (
              <ListCard
                key={s.job_id}
                testId="scheduled-job-card"
                title={jobLink(s)}
                badge={scheduledBadge}
                facts={facts(s.customer, s.work_on)}
                actions={takeButton(s)}
              />
            ))}
            {readyWork.map((w) => (
              <ListCard
                key={w.work_order_id}
                testId="scheduled-job-card"
                title={workTitle(w)}
                badge={scheduledBadge}
                facts={facts(w.customer, w.work_on)}
                actions={takeWorkButton(w)}
              />
            ))}
          </ListCards>
        }
      />
    </div>
  );
}

// ---------------------------------------------------------------- the job on the tablet

export function TabletJob() {
  const { checkoutId = "" } = useParams();
  const offline = useOffline();
  const navigate = useNavigate();
  const job = offline.jobs.find((j) => j.checkoutId === checkoutId);
  const answer = job ? undefined : offline.answers.find((a) => a.checkoutId === checkoutId);
  // Explore #10: which work order was checked in, and how many are left on the job (read once).
  const [checkedIn, setCheckedIn] = useState<CheckedInWorkOrder | "unknown">("unknown");
  const answered = !!answer;
  useEffect(() => {
    if (!answered) return;
    let live = true;
    void loadCheckedInWorkOrder(checkoutId).then((w) => {
      if (live) setCheckedIn(w);
    });
    return () => {
      live = false;
    };
  }, [answered, checkoutId]);
  if (!job) {
    // E14: after check-in the job has left the tablet; the server's answer is kept for the screen.
    return (
      <div className="flex flex-col gap-4">
        <OfflineBanner />
        <FormPage
          title={answer ? `Job ${answer.jobNumber}` : "Job"}
          testId="screen-tablet-job"
          actions={
            <Button variant="neutral" onClick={() => void navigate(paths.tablet)}>
              Back to My jobs
            </Button>
          }
        >
          <FormMessage>{answer ? checkInAnswerWords(answer.jobNumber, answer.outcome, answer.problems ?? [], checkedIn) : "This job isn't on this tablet."}</FormMessage>
        </FormPage>
      </div>
    );
  }
  return <TabletJobView job={job} />;
}

function TabletJobView({ job }: { job: OfflineJob }) {
  const p = job.packet;
  const offline = useOffline();
  const business = useBusiness();
  // Explore #10 (overseer 2026-12-27): on a job with more than one work order the screen names the
  // work order, work order 1 too, as the office's Work order page does: "Job 1347, work order 1",
  // "Finish work order 1 of job 1347?", "3 on this work order". A job with one work order, and work
  // orders off, keep the job's words. work_orders_on_job comes with the packet since jobs 0.10.8; an
  // older packet has none, and then only work order 2 and up are named, as before.
  const woNumber = p.work_order_number ?? 1;
  const onJob = (p as { work_orders_on_job?: number }).work_orders_on_job ?? 1;
  const isWorkOrder = !!p.work_order_id && (woNumber > 1 || onJob > 1);
  const title = isWorkOrder ? `Job ${p.job_number}, work order ${woNumber}` : `Job ${p.job_number}`;
  const finishLabel = isWorkOrder ? "Finish work order" : "Finish job";
  const crew = p.crew ?? [];
  // One Hours and Minutes row per person ("Time per person" on and someone on the crew); else one row.
  const people: { id: string; name: string }[] =
    p.time_per_person && crew.length ? [{ id: job.userId, name: p.person_name }, ...crew.map((c) => ({ id: c.user_id, name: c.name }))] : [{ id: job.userId, name: p.person_name }];
  const perPerson = people.length > 1;
  const nameOf = (id: string | undefined) => (!id || id === job.userId ? p.person_name : (crew.find((c) => c.user_id === id)?.name ?? p.person_name));
  const locked = !!job.finished;
  const [boxes, setBoxes] = useState<Record<string, { h: string; m: string }>>({});
  const [timeProblems, setTimeProblems] = useState<Record<string, string | null>>({});
  const [note, setNote] = useState("");
  const [noteProblem, setNoteProblem] = useState<string | null>(null);
  const [finishing, setFinishing] = useState(false);
  const [doneOn, setDoneOn] = useState(shopToday());
  const [doneProblem, setDoneProblem] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const guard = async (code: string, act: () => Promise<unknown> | unknown) => {
    if (busy) return false;
    setBusy(true);
    setError(null);
    try {
      await act();
      return true;
    } catch (e) {
      const m = (e as { message?: string })?.message;
      setError(m && isDatabaseMessage(m) ? makeError(m, `${code}-REFUSED`, title, business) : makeError(`We couldn't save it on this tablet. Try again.`, `${code}-FAILED`, title, business));
      return false;
    } finally {
      setBusy(false);
    }
  };

  const box = (id: string) => boxes[id] ?? { h: "", m: "" };
  const setBox = (id: string, part: "h" | "m", v: string) => setBoxes((b) => ({ ...b, [id]: { ...(b[id] ?? { h: "", m: "" }), [part]: v } }));
  const onAddTime = async () => {
    // Rows left blank are skipped; with every row blank the first row says why.
    const filled = people.filter((x) => box(x.id).h.trim() || box(x.id).m.trim());
    const rows = filled.length ? filled : people.slice(0, 1);
    const day = shopToday();
    const problems: Record<string, string | null> = {};
    const lines: { id: string; minutes: number }[] = [];
    for (const x of rows) {
      const t = checkAddTime(box(x.id).h, box(x.id).m);
      if (t.problem || t.minutes === null) {
        problems[x.id] = t.problem;
        continue;
      }
      // E3: at most 24 hours a day for each person, over every job on this tablet.
      const theirs = offline.jobs.flatMap((j) => j.timeEntries.filter((e) => (e.user_id ?? j.userId) === x.id));
      if (overDay(theirs, day, t.minutes)) {
        problems[x.id] = dayLimitWords(x.name, dateWords(day));
        continue;
      }
      lines.push({ id: x.id, minutes: t.minutes });
    }
    setTimeProblems(problems);
    if (Object.keys(problems).length) return;
    const ok = await guard("ADD-TIME", async () => {
      for (const l of lines) await addTime(job.checkoutId, l.minutes, day, perPerson && l.id !== job.userId ? l.id : null);
    });
    if (ok) setBoxes({});
  };
  const onAddNote = async () => {
    const problem = checkAddNote(note);
    setNoteProblem(problem);
    if (problem) return;
    if (await guard("ADD-NOTE", () => addNote(job.checkoutId, note.trim()))) setNote("");
  };
  const onPhoto = async (file: File | undefined) => {
    if (!file) return;
    // Audit C4: pictures only, up to 10 MB, checked before the photo is saved on the tablet.
    const problem = checkPhoto(file);
    if (problem) {
      setError(makeError(problem, "ADD-PHOTO-REFUSED", title, business));
      return;
    }
    await guard("ADD-PHOTO", () => addPhoto(job.checkoutId, file));
  };
  const onFinish = async () => {
    const problem = checkFinish(doneOn, shopToday());
    setDoneProblem(problem);
    if (problem) return;
    if (await guard("FINISH", () => finish(job.checkoutId, doneOn))) setFinishing(false);
  };

  // Phase 3: the Parts tab, only when the packet has parts (the inventory add-on is on).
  const packetParts = p.parts ?? null;
  const onSavePart = (itemId: string, qty: number | null) =>
    guard("PART", () => (qty === null ? clearPartUsed(job.checkoutId, itemId) : setPartUsed(job.checkoutId, itemId, qty)));

  const total = job.timeEntries.reduce((n, t) => n + t.minutes, 0);
  const line = localLine(job);
  const site = p.site as { name?: string; street?: string; city?: string };
  const machine = p.machine as { name?: string; serial?: string } | null;
  const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

  // Slice 5.2: the packet's certification warnings (shell's packet type doesn't name the key yet).
  // Slice 5.4: the planning warnings follow them (the database's sentences, given "Warning: " here
  // as the certification ones already have).
  const warnings = (((p as { warnings?: unknown }).warnings as string[] | undefined) ?? []).map((w) => (w.startsWith("Warning: ") ? w : `Warning: ${w}`));
  // Slice 5.4: the work order's documents and the whole job's (shown when the packet has any, or is a work order's).
  const documents = ((p as { documents?: unknown }).documents as PacketDocument[] | undefined) ?? [];
  const showDocuments = documents.length > 0 || !!p.work_order_id;
  const details = (
    <div className="flex flex-col gap-4">
      <WarningBox warnings={warnings} testId="tablet-warnings" />
      <p data-testid="tablet-description" className="m-0 whitespace-pre-wrap wrap-anywhere text-body text-text">
        {p.description}
      </p>
      {p.work_order_notes?.trim() ? (
        <p data-testid="tablet-work-order-notes" className="m-0 whitespace-pre-wrap wrap-anywhere text-body text-text">
          {p.work_order_notes}
        </p>
      ) : null}
    </div>
  );
  const time = (
    <div className="flex flex-col gap-4">
      {job.timeEntries.length ? (
        <ul className="m-0 flex flex-col gap-2 pl-6 text-body text-text">
          {job.timeEntries.map((t) => (
            <li key={t.id} data-testid="tablet-time">
              {perPerson ? `${nameOf(t.user_id)}: ` : ""}
              {minutesToWords(t.minutes)} on {dateWords(t.work_on)}
            </li>
          ))}
        </ul>
      ) : (
        <Note>No time yet.</Note>
      )}
      {total ? <Note testId="tablet-time-total">Total: {minutesToWords(total)}</Note> : null}
      {locked ? null : (
        <div className="flex flex-col gap-3">
          {people.map((x, i) => {
            // The first row keeps today's ids (time-hours, time-minutes); per person, each row is named.
            const suffix = i === 0 ? "" : `-${i}`;
            return (
              <div key={x.id} data-testid="tablet-time-person" className="flex flex-wrap items-end gap-3">
                <Field
                  id={`time-hours${suffix}`}
                  label={perPerson ? `${x.name} hours` : "Hours"}
                  inputMode="numeric"
                  value={box(x.id).h}
                  onChange={(e) => setBox(x.id, "h", e.target.value)}
                />
                <Field
                  id={`time-minutes${suffix}`}
                  label={perPerson ? `${x.name} minutes` : "Minutes"}
                  inputMode="numeric"
                  value={box(x.id).m}
                  onChange={(e) => setBox(x.id, "m", e.target.value)}
                  error={timeProblems[x.id] ?? null}
                />
              </div>
            );
          })}
          <Button variant="neutral" className="w-fit" onClick={() => void onAddTime()} disabled={busy}>
            Add time
          </Button>
        </div>
      )}
    </div>
  );
  const notes = (
    <div className="flex flex-col gap-4">
      {job.notes.length ? (
        <ul className="m-0 flex flex-col gap-2 pl-6 text-body text-text">
          {job.notes.map((n) => (
            <li key={n.id} data-testid="tablet-note" className="whitespace-pre-wrap wrap-anywhere">
              {n.body}
            </li>
          ))}
        </ul>
      ) : (
        <Note>No notes yet.</Note>
      )}
      {locked ? null : (
        <div className="flex flex-wrap items-end gap-3">
          <Field id="note-body" label="Note" value={note} onChange={(e) => setNote(e.target.value)} error={noteProblem} />
          <Button variant="neutral" onClick={() => void onAddNote()} disabled={busy}>
            Add note
          </Button>
        </div>
      )}
    </div>
  );
  const photos = (
    <div className="flex flex-col gap-4">
      {job.photos.length ? (
        <ul className="m-0 flex list-none flex-wrap gap-3 p-0">
          {job.photos.map((ph) => (
            <li key={ph.id} data-testid="tablet-photo">
              <img src={photoUrl(job.checkoutId, ph.id)} alt={ph.caption ?? "Photo"} className="w-menu max-w-full rounded-card border border-border" />
            </li>
          ))}
        </ul>
      ) : (
        <Note>No photos yet.</Note>
      )}
      {locked ? null : (
        <label className="inline-flex min-h-touch w-fit cursor-pointer items-center rounded-control border border-border bg-surface px-4 text-body font-medium text-text">
          Take photo
          <input
            type="file"
            accept="image/jpeg,image/png,image/heic,image/webp,.heic"
            capture="environment"
            hidden
            data-testid="take-photo"
            disabled={busy}
            onChange={(e) => {
              void onPhoto(e.target.files?.[0]);
              e.target.value = "";
            }}
          />
        </label>
      )}
    </div>
  );

  return (
    <div className="flex flex-col gap-4">
      <OfflineBanner />
      {line ? <FormMessage>{line}</FormMessage> : null}
      {job.finished ? <Note testId="tablet-finished">Finished on {dateWords(job.finished.doneOn)}.</Note> : null}
      {error ? <ErrorBox error={error} /> : null}
      <DetailPage
        title={title}
        badge={localBadge(job)}
        testId="screen-tablet-job"
        actions={
          locked ? null : (
            <Button variant="main" onClick={() => { setDoneOn(shopToday()); setDoneProblem(null); setFinishing(true); }} disabled={busy}>
              {finishLabel}
            </Button>
          )
        }
        facts={[
          { label: "Customer", value: dash(p.customer) },
          { label: "Contact", value: dash([p.customer_contact, p.customer_phone].filter(Boolean).join(", ")) },
          { label: "Site", value: dash([site?.name, site?.street, site?.city].filter(Boolean).join(", ")) },
          { label: "Machine", value: dash(machine ? [machine.name, machine.serial].filter(Boolean).join(", ") : null) },
          { label: "Job type", value: dash(p.job_type) },
          ...(p.work_order_id
            ? [
                { label: "Work order", value: [`WO ${woNumber}`, p.work_order_title?.trim()].filter(Boolean).join(" ") },
                { label: "Crew", value: crew.length ? crew.map((c) => c.name).join(", ") : "None" },
              ]
            : []),
          { label: "Certifications needed", value: p.certifications.length ? p.certifications.join(", ") : "None" },
          { label: "Day", value: dateWords(p.work_on) },
          { label: "Due", value: dash(dateWords(p.due_on)) },
        ]}
        tabs={[
          { id: "details", label: "Details", content: details },
          { id: "time", label: "Time", content: time },
          { id: "notes", label: "Notes", content: notes },
          { id: "photos", label: "Photos", content: photos },
          ...(showDocuments ? [{ id: "documents", label: "Documents", content: <TabletDocuments checkoutId={job.checkoutId} /> }] : []),
          ...(packetParts
            ? [{
                id: "parts",
                label: "Parts",
                content: <TabletPartsTab parts={packetParts} used={partsUsedOn(job)} locked={locked} busy={busy} save={onSavePart} workOrder={isWorkOrder} />,
              }]
            : []),
        ]}
      />
      {finishing ? (
        <ConfirmDialog
          title={finishTitle(p.job_number, isWorkOrder ? woNumber : null)}
          message={
            <Field id="done-on" label="Done day" type="date" value={doneOn} max={shopToday()} onChange={(e) => setDoneOn(e.target.value)} error={doneProblem} />
          }
          confirmLabel={finishLabel}
          cancelLabel="Keep working"
          busyLabel="Saving…"
          busy={busy}
          onConfirm={() => void onFinish()}
          onCancel={() => setFinishing(false)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </div>
  );
}
