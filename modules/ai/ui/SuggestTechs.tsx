import { useCallback, useRef, useState } from "react";
import { useFrame } from "@/components/app/AppFrame";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError } from "@/lib/errors";
import { useOnline } from "@/lib/offline";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import {
  approveAllQuestion,
  approveAllResult,
  canSuggest,
  hhmm,
  orderSuggestions,
  readSuggestReply,
  SUGGEST_MESSAGES,
  SUGGEST_WORDS,
  suggestionBadge,
  type SuggestReply,
} from "./suggestRules";

/**
 * "Suggest techs" on the Schedule screen (modules/ai/SPEC.md "Phase 4, part 2", Screens), for
 * scheduling's Schedule list to place under its title:
 *
 *   import { SuggestTechs } from "@modules/ai/ui/SuggestTechs";   ...   <SuggestTechs onChanged={reload} />
 *
 * Office and admin with AI on see the button (techs see nothing). A press asks the AI service
 * (POST /suggest at VITE_HBS_AI_URL, the person's own token); the service saves proposals and the
 * panel lists them from ai_suggestion_v1: job, person, day, start time, reason, each with Approve
 * and Skip, and "Approve all" (asks "Schedule all 12?" first, then says what happened). Nothing is
 * scheduled until a person approves; approving goes through scheduling_assign in the database.
 * `onChanged` lets the Schedule list reload after an approval.
 */

const SCREEN = "Schedule";
const AI_URL = ((import.meta.env.VITE_HBS_AI_URL as string | undefined) ?? "http://127.0.0.1:8787").replace(/\/+$/, "");

type Suggestion = {
  id: string;
  job_id: string;
  job_number: number | null;
  job_type_name: string | null;
  person_name: string | null;
  work_on: string;
  start_time: string | null;
  reason: string;
  status: string;
};

function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

async function pressSuggest(): Promise<SuggestReply> {
  try {
    const { data } = await db().auth.getSession();
    const token = data.session?.access_token;
    if (!token) return readSuggestReply({ status: "not_asked", message: SUGGEST_MESSAGES.signIn });
    const res = await fetch(`${AI_URL}/suggest`, { method: "POST", headers: { Authorization: `Bearer ${token}` } });
    return readSuggestReply(await res.json());
  } catch {
    return readSuggestReply(null);
  }
}

async function loadPress(agentLogId: string): Promise<Suggestion[]> {
  const { data, error } = await db()
    .from("ai_suggestion_v1")
    .select("id, job_id, job_number, job_type_name, person_name, work_on, start_time, reason, status")
    .eq("agent_log_id", agentLogId)
    .order("work_on")
    .order("start_time");
  if (error) throw error;
  return orderSuggestions((data ?? []) as Suggestion[]);
}

/** "Dec 21, 2026" (GUI_Standards §10) from a date. */
function dayWords(iso: string): string {
  const [y, m, d] = iso.split("-").map(Number);
  if (!y || !m || !d) return iso;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

export function SuggestTechs({ onChanged }: { onChanged?: () => void }) {
  const { state } = useSession();
  const online = useOnline();
  const { layout } = useFrame();
  const signedIn = state.status === "signed-in";
  const role = signedIn ? state.me.role : "";
  const business = signedIn ? state.me.businessName : null;
  const aiOn = signedIn && state.modules.some((m) => m.code === "ai");

  const [busy, setBusy] = useState(false);
  // One press at a time. State alone is too late: a second press can land before the screen redraws.
  const working = useRef(false);
  const start = () => {
    if (working.current) return false;
    working.current = true;
    setBusy(true);
    return true;
  };
  const finish = () => {
    working.current = false;
    setBusy(false);
  };
  const [reply, setReply] = useState<SuggestReply | null>(null);
  const [rows, setRows] = useState<Suggestion[]>([]);
  const [note, setNote] = useState<string | null>(null);
  const [rowNote, setRowNote] = useState<Record<string, string>>({});
  const [failed, setFailed] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);

  const reload = useCallback(async (logId: string) => {
    try {
      setRows(await loadPress(logId));
    } catch {
      setFailed(CANT_REACH_MESSAGE);
    }
  }, []);

  if (!canSuggest(role, aiOn)) return null;

  const press = async () => {
    if (!online || !start()) return;
    setNote(null);
    setRowNote({});
    setFailed(null);
    setRows([]);
    const r = await pressSuggest();
    setReply(r);
    if (r.status === "suggested" && r.agent_log_id) await reload(r.agent_log_id);
    finish();
  };

  const decide = async (s: Suggestion, how: "approve" | "skip") => {
    if (!reply?.agent_log_id || !start()) return;
    setFailed(null);
    try {
      if (how === "approve") {
        const { data, error } = await db().rpc("ai_approve_suggestion", { id: s.id });
        if (error) throw error;
        const row = (Array.isArray(data) ? data[0] : data) as { status: string; message: string | null } | undefined;
        if (row?.status === "stale") setRowNote((n) => ({ ...n, [s.id]: SUGGEST_MESSAGES.stale }));
        // Slice 5.2: certifications warn, never block. The database's warning shows on the row.
        if (row?.status === "approved" && row.message) setRowNote((n) => ({ ...n, [s.id]: row.message as string }));
        if (row?.status === "approved") onChanged?.();
      } else {
        const { error } = await db().rpc("ai_skip_suggestion", { id: s.id });
        if (error) throw error;
      }
    } catch (e) {
      const msg = (e as { message?: string }).message ?? "";
      setFailed((Object.values(SUGGEST_MESSAGES) as string[]).includes(msg) ? msg : CANT_REACH_MESSAGE);
    }
    await reload(reply.agent_log_id);
    finish();
  };

  const approveAll = async () => {
    if (!reply?.agent_log_id || !start()) return;
    setFailed(null);
    try {
      const { data, error } = await db().rpc("ai_approve_all", { agent_log_id: reply.agent_log_id });
      if (error) throw error;
      const row = (Array.isArray(data) ? data[0] : data) as { scheduled: number; stale: number } | undefined;
      setNote(approveAllResult(row?.scheduled ?? 0, row?.stale ?? 0));
      if ((row?.scheduled ?? 0) > 0) {
        onChanged?.();
        // Slice 5.2: each approved suggestion's warnings (certifications warn, never block).
        const warned = await db().rpc("ai_suggestion_warnings", { agent_log_id: reply.agent_log_id });
        if (warned.error) throw warned.error;
        const notes: Record<string, string> = {};
        for (const w of (warned.data ?? []) as { suggestion_id: string; warning: string }[]) {
          notes[w.suggestion_id] = notes[w.suggestion_id] ? `${notes[w.suggestion_id]} ${w.warning}` : w.warning;
        }
        setRowNote((n) => ({ ...n, ...notes }));
      }
    } catch (e) {
      const msg = (e as { message?: string }).message ?? "";
      setFailed((Object.values(SUGGEST_MESSAGES) as string[]).includes(msg) ? msg : CANT_REACH_MESSAGE);
    }
    setAsking(false);
    await reload(reply.agent_log_id);
    finish();
  };

  const open = rows.filter((r) => r.status === "proposed");
  const actions = (s: Suggestion) =>
    s.status === "proposed" ? (
      <div className="flex justify-end gap-3">
        <Button variant="neutral" disabled={busy} onClick={() => void decide(s, "skip")}>
          {SUGGEST_WORDS.skip}
        </Button>
        <Button variant="neutral" disabled={busy} onClick={() => void decide(s, "approve")}>
          {SUGGEST_WORDS.approve}
        </Button>
      </div>
    ) : null;
  const badge = (s: Suggestion) => {
    const b = suggestionBadge(s.status);
    return <StatusBadge tone={b.tone} label={b.label} />;
  };
  const jobLabel = (s: Suggestion) => [s.job_number ? `#${s.job_number}` : "", s.job_type_name ?? ""].filter(Boolean).join(" ");

  return (
    <section className="flex flex-col gap-4" data-testid="ai-suggest">
      <div className="flex flex-wrap items-center gap-3">
        <Button variant="neutral" disabled={busy || !online} onClick={() => void press()} data-testid="ai-suggest-button">
          {busy && !reply ? SUGGEST_WORDS.suggesting : SUGGEST_WORDS.button}
        </Button>
        {open.length > 0 ? (
          <Button variant="neutral" disabled={busy} onClick={() => setAsking(true)} data-testid="ai-approve-all">
            {SUGGEST_WORDS.approveAll}
          </Button>
        ) : null}
      </div>
      {!online ? <FormMessage>{SUGGEST_MESSAGES.offline}</FormMessage> : null}
      {reply && reply.message === SUGGEST_MESSAGES.broken ? (
        <ErrorBox error={makeError(SUGGEST_MESSAGES.broken, "AI-SUGGEST-NOT-WORKING", SCREEN, business)} />
      ) : reply ? (
        <FormMessage>{reply.message}</FormMessage>
      ) : null}
      {note ? <FormMessage>{note}</FormMessage> : null}
      {failed ? <ErrorBox error={makeError(failed, "AI-SUGGEST-DECIDE", SCREEN, business)} /> : null}
      {rows.length === 0 ? null : layout === "touch" ? (
        <ListCards>
          {rows.map((s) => (
            <ListCard
              key={s.id}
              testId={`ai-suggestion-${s.id}`}
              title={jobLabel(s)}
              badge={badge(s)}
              facts={[`${s.person_name ?? ""} · ${dayWords(s.work_on)} ${hhmm(s.start_time)}`, rowNote[s.id] ?? s.reason].join(" · ")}
              actions={actions(s)}
            />
          ))}
        </ListCards>
      ) : (
        <ListTable head={[SUGGEST_WORDS.colJob, "Status", SUGGEST_WORDS.colPerson, SUGGEST_WORDS.colDay, SUGGEST_WORDS.colStart, SUGGEST_WORDS.colReason, SUGGEST_WORDS.colActions]}>
          {rows.map((s) => (
            <tr key={s.id} data-testid={`ai-suggestion-${s.id}`}>
              <ListCell className="font-semibold">{jobLabel(s)}</ListCell>
              <ListCell>{badge(s)}</ListCell>
              <ListCell>{s.person_name ?? ""}</ListCell>
              <ListCell>{dayWords(s.work_on)}</ListCell>
              <ListCell>{hhmm(s.start_time)}</ListCell>
              <ListCell className="text-text-muted">{rowNote[s.id] ?? s.reason}</ListCell>
              <ListCell>{actions(s)}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
      {asking ? (
        <ConfirmDialog
          title={SUGGEST_WORDS.approveAll}
          message={approveAllQuestion(open.length)}
          confirmLabel={SUGGEST_WORDS.scheduleAll}
          busyLabel={SUGGEST_WORDS.scheduleAll}
          cancelLabel={SUGGEST_WORDS.cancel}
          busy={busy}
          onConfirm={() => void approveAll()}
          onCancel={() => setAsking(false)}
        />
      ) : null}
    </section>
  );
}
