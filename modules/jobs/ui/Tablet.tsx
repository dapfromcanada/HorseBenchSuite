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
import { addNote, addPhoto, addTime, finish, isPhone, partsUsedOn, photoUrl, setPartUsed, clearPartUsed, syncNow, takeOut, useOffline, type OfflineJob } from "@/lib/offline";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { dateWords, db, loadNames, must, saveError, useBusiness, useMyId } from "./data";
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
  dayLimitWords,
  overDay,
  FIELD_WORDS,
  isDatabaseMessage,
  minutesToWords,
  recalledWords,
  todayIn,
} from "./rules";

/**
 * The field screens (SPEC Phase 2 "The tablet"; seam with shell agreed by mail 2026-12-07). They
 * read and write only shell's offline store (@/lib/offline), so they work with no signal: My jobs
 * (/m/jobs/tablet) and the job on the tablet (/m/jobs/tablet/:checkoutId). Online, My jobs also
 * lists the jobs scheduled for me that can be taken out (scheduling_assignment_v1).
 * Every field screen shows the offline banner at the top (GUI_Standards §10: "Field screens
 * always show sync status").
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

export function MyJobs() {
  const offline = useOffline();
  const myId = useMyId();
  const business = useBusiness();
  const navigate = useNavigate();
  const phone = isPhone();
  const [scheduled, setScheduled] = useState<Scheduled[] | null>(null);
  const [loadError, setLoadError] = useState<AppError | null>(null);
  const [taking, setTaking] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);

  const load = useCallback(async () => {
    if (!offline.online || !myId) {
      setScheduled(null);
      return;
    }
    setLoadError(null);
    try {
      const [a, names, zone] = await Promise.all([
        db()
          .from("scheduling_assignment_v1")
          .select("job_id, job_number, work_on, job_type_name, customer_id, job_status, user_id")
          .eq("user_id", myId)
          .eq("job_status", "scheduled")
          .order("work_on"),
        loadNames(),
        db().from("foundation_client_v1").select("time_zone").maybeSingle(),
      ]);
      const z = (must(zone) as { time_zone: string } | null)?.time_zone;
      if (z) saveZone(z);
      const rows = (must(a) ?? []) as { job_id: string; job_number: number; work_on: string; job_type_name: string | null; customer_id: string }[];
      setScheduled(
        rows.map((r) => ({ ...r, customer: names.customers.find((c) => c.id === r.customer_id)?.name ?? "" })),
      );
    } catch {
      setLoadError(makeError(CANT_REACH_MESSAGE, "MY-JOBS-LOAD", "My jobs", business));
    }
  }, [offline.online, myId, business]);
  useEffect(() => {
    void load();
  }, [load]);

  const out = new Set(offline.jobs.map((j) => j.packet.job_id));
  const ready = (scheduled ?? []).filter((s) => !out.has(s.job_id));

  const take = async (jobId: string) => {
    if (taking) return;
    setTaking(jobId);
    setError(null);
    try {
      const j = await takeOut(jobId);
      void navigate(paths.tabletJob(j.checkoutId));
    } catch (e) {
      // The store's OfflineError: the database's sentence and code, or code "NETWORK".
      const err = e as { message?: string; code?: string };
      setError(
        err.code === "NETWORK" || !err.message
          ? makeError(CANT_REACH_MESSAGE, "TAKE-OUT-NETWORK", "My jobs", business)
          : saveError({ message: err.message, code: err.code }, "job", "TAKE-OUT", "My jobs", business),
      );
      void load();
    } finally {
      setTaking(null);
    }
  };

  const tabletLink = (j: OfflineJob) => (
    <Link to={paths.tabletJob(j.checkoutId)} className="text-text underline underline-offset-4">
      Job {j.packet.job_number}
    </Link>
  );
  const takeButton = (s: Scheduled) =>
    phone ? null : (
      <Button variant="neutral" onClick={() => void take(s.job_id)} disabled={!!taking}>
        {taking === s.job_id ? "Taking out…" : "Take out"}
      </Button>
    );
  const jobLink = (s: Scheduled) => (
    <Link to={paths.job(s.job_id)} className="text-text underline underline-offset-4">
      Job {s.job_number}
    </Link>
  );
  const facts = (customer: string | null, day: string) => [customer, dateWords(day)].filter(Boolean).join(" · ");
  const nothing = offline.ready && offline.jobs.length === 0 && ready.length === 0;

  return (
    <div className="flex flex-col gap-4">
      <OfflineBanner />
      <ListPage
        title="My jobs"
        testId="screen-my-jobs"
        intro={phone ? <span data-testid="use-tablet">{FIELD_WORDS.useTablet}</span> : undefined}
        search={
          error || loadError ? (
            <div className="flex flex-col gap-3">
              {error ? <ErrorBox error={error} /> : null}
              {loadError ? <ErrorBox error={loadError} /> : null}
            </div>
          ) : undefined
        }
        empty={nothing ? <Note testId="my-jobs-empty">{scheduled === null && !offline.online ? "No jobs on this tablet." : "No jobs to take out."}</Note> : undefined}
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
              <tr key={s.job_id} data-testid="scheduled-job-row">
                <ListCell>{jobLink(s)}</ListCell>
                <ListCell>
                  <StatusBadge tone="todo" label="Scheduled" />
                </ListCell>
                <ListCell>{s.customer}</ListCell>
                <ListCell>{dateWords(s.work_on)}</ListCell>
                <ListCell>{takeButton(s)}</ListCell>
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
                badge={<StatusBadge tone="todo" label="Scheduled" />}
                facts={facts(s.customer, s.work_on)}
                actions={takeButton(s)}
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
  if (!job) {
    // E14: after check-in the job has left the tablet; the server's answer is kept for the screen.
    const answer = offline.answers.find((a) => a.checkoutId === checkoutId);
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
          <FormMessage>{answer ? checkInAnswerWords(answer.jobNumber, answer.outcome, answer.problems ?? []) : "This job isn't on this tablet."}</FormMessage>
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
  const title = `Job ${p.job_number}`;
  const locked = !!job.finished;
  const [hours, setHours] = useState("");
  const [minutes, setMinutes] = useState("");
  const [note, setNote] = useState("");
  const [timeProblem, setTimeProblem] = useState<string | null>(null);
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

  const onAddTime = async () => {
    const t = checkAddTime(hours, minutes);
    setTimeProblem(t.problem);
    if (t.problem || t.minutes === null) return;
    const m = t.minutes;
    // E3: at most 24 hours a day for the person, over every job on this tablet.
    const day = shopToday();
    if (overDay(offline.jobs.filter((j) => j.userId === job.userId).flatMap((j) => j.timeEntries), day, m)) {
      setTimeProblem(dayLimitWords(p.person_name, dateWords(day)));
      return;
    }
    if (await guard("ADD-TIME", () => addTime(job.checkoutId, m, day))) {
      setHours("");
      setMinutes("");
    }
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
  const warnings = ((p as { warnings?: unknown }).warnings as string[] | undefined) ?? [];
  const details = (
    <div className="flex flex-col gap-4">
      <WarningBox warnings={warnings} testId="tablet-warnings" />
      <p data-testid="tablet-description" className="m-0 whitespace-pre-wrap wrap-anywhere text-body text-text">
        {p.description}
      </p>
    </div>
  );
  const time = (
    <div className="flex flex-col gap-4">
      {job.timeEntries.length ? (
        <ul className="m-0 flex flex-col gap-2 pl-6 text-body text-text">
          {job.timeEntries.map((t) => (
            <li key={t.id} data-testid="tablet-time">
              {minutesToWords(t.minutes)} on {dateWords(t.work_on)}
            </li>
          ))}
        </ul>
      ) : (
        <Note>No time yet.</Note>
      )}
      {total ? <Note testId="tablet-time-total">Total: {minutesToWords(total)}</Note> : null}
      {locked ? null : (
        <div className="flex flex-wrap items-end gap-3">
          <Field id="time-hours" label="Hours" inputMode="numeric" value={hours} onChange={(e) => setHours(e.target.value)} />
          <Field id="time-minutes" label="Minutes" inputMode="numeric" value={minutes} onChange={(e) => setMinutes(e.target.value)} error={timeProblem} />
          <Button variant="neutral" onClick={() => void onAddTime()} disabled={busy}>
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
              Finish job
            </Button>
          )
        }
        facts={[
          { label: "Customer", value: dash(p.customer) },
          { label: "Contact", value: dash([p.customer_contact, p.customer_phone].filter(Boolean).join(", ")) },
          { label: "Site", value: dash([site?.name, site?.street, site?.city].filter(Boolean).join(", ")) },
          { label: "Machine", value: dash(machine ? [machine.name, machine.serial].filter(Boolean).join(", ") : null) },
          { label: "Job type", value: dash(p.job_type) },
          { label: "Certifications needed", value: p.certifications.length ? p.certifications.join(", ") : "None" },
          { label: "Day", value: dateWords(p.work_on) },
          { label: "Due", value: dash(dateWords(p.due_on)) },
        ]}
        tabs={[
          { id: "details", label: "Details", content: details },
          { id: "time", label: "Time", content: time },
          { id: "notes", label: "Notes", content: notes },
          { id: "photos", label: "Photos", content: photos },
          ...(packetParts
            ? [{
                id: "parts",
                label: "Parts",
                content: <TabletPartsTab parts={packetParts} used={partsUsedOn(job)} locked={locked} busy={busy} save={onSavePart} />,
              }]
            : []),
        ]}
      />
      {finishing ? (
        <ConfirmDialog
          title={`Finish job ${p.job_number}?`}
          message={
            <Field id="done-on" label="Done day" type="date" value={doneOn} max={shopToday()} onChange={(e) => setDoneOn(e.target.value)} error={doneProblem} />
          }
          confirmLabel="Finish job"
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
