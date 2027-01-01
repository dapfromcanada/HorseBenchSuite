import { useState } from "react";
import { Field } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { mode } from "@/lib/supabase";
import { kioskAddress, kioskScan, loadKioskSetup, saveKioskSetup, type KioskSetup } from "./data";
import { answerTone, looksLikeKey, SCREEN_WORDS, type ScanAnswer } from "./rules";

/**
 * Kiosk (/kiosk, full screen): enter the station's key once (kept on this tablet); then scan the
 * badge, scan or type the work order, press Start or Stop; a big result and its warnings. No menu,
 * no other page, no sign-in: the key can only add scans (stations_scan), the same call a scan point
 * makes. "Forget key" clears this tablet.
 */
export function KioskPage() {
  const [setup, setSetup] = useState<KioskSetup | null>(() => loadKioskSetup());
  return (
    <main className="flex min-h-screen flex-col gap-6 bg-background p-6 text-text" data-testid="screen-kiosk">
      <h1 className="m-0 text-title font-semibold">Scan station</h1>
      {setup ? <KioskScan setup={setup} onForget={() => { saveKioskSetup(null); setSetup(null); }} /> : <KioskKey onSaved={setSetup} />}
    </main>
  );
}

function KioskKey({ onSaved }: { onSaved: (s: KioskSetup) => void }) {
  const [key, setKey] = useState("");
  const [email, setEmail] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const hosted = mode.kind === "hosted";
  const save = async () => {
    if (!looksLikeKey(key)) return setProblem(SCREEN_WORDS.kioskNotKey);
    setBusy(true);
    try {
      const where = await kioskAddress(email);
      if (!where) return setProblem(SCREEN_WORDS.kioskNoAnswer);
      const s = { ...where, deviceKey: key.trim() };
      saveKioskSetup(s);
      onSaved(s);
    } catch {
      setProblem(SCREEN_WORDS.kioskNoAnswer);
    } finally {
      setBusy(false);
    }
  };
  return (
    <form className="flex flex-col gap-4" onSubmit={(e) => { e.preventDefault(); void save(); }}>
      <p className="m-0 text-body">{SCREEN_WORDS.kioskNeedsKey}</p>
      {hosted ? <Field id="kiosk-email" label="An email of your business (to find it)" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /> : null}
      <Field id="kiosk-key" label="Station key" value={key} autoComplete="off" onChange={(e) => { setKey(e.target.value); setProblem(null); }} error={problem} />
      <div>
        <Button variant="main" type="submit" disabled={busy}>
          {busy ? "Saving…" : "Save key"}
        </Button>
      </div>
    </form>
  );
}

function KioskScan({ setup, onForget }: { setup: KioskSetup; onForget: () => void }) {
  const [badge, setBadge] = useState("");
  const [workOrder, setWorkOrder] = useState("");
  const [busy, setBusy] = useState(false);
  const [answer, setAnswer] = useState<ScanAnswer | null>(null);
  const focus = (id: string) => document.getElementById(id)?.focus();

  const send = async (action: "start" | "stop") => {
    if (!badge.trim() || !workOrder.trim()) return;
    setBusy(true);
    const a = await kioskScan(setup, badge.trim(), workOrder.trim(), action);
    setBusy(false);
    setAnswer(a);
    setBadge("");
    setWorkOrder("");
    focus("kiosk-badge");
  };
  const tone = answer ? answerTone(answer) : null;

  return (
    <div className="flex flex-col gap-6">
      <Field id="kiosk-badge" label="Badge" autoFocus autoComplete="off" value={badge}
        onChange={(e) => { setBadge(e.target.value); setAnswer(null); }}
        onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); focus("kiosk-work-order"); } }} />
      <Field id="kiosk-work-order" label="Work order" autoComplete="off" value={workOrder} hint="Job number and work order, like 1352-2"
        onChange={(e) => setWorkOrder(e.target.value)} />
      <div className="flex gap-4">
        <Button variant="main" disabled={busy} onClick={() => void send("start")} data-testid="kiosk-start">Start</Button>
        <Button disabled={busy} onClick={() => void send("stop")} data-testid="kiosk-stop">Stop</Button>
      </div>
      {answer ? (
        <div data-testid="kiosk-answer" data-result={answer.result}
          className={tone === "done" ? "flex flex-col gap-2 rounded-card border border-success-text bg-success-bg p-6 text-success-text"
                                     : "flex flex-col gap-2 rounded-card border border-danger-text bg-danger-bg p-6 text-danger-text"}>
          <span className="text-title font-semibold">{answer.message}</span>
          {(answer.warnings ?? []).map((w) => (
            <span key={w} className="rounded-control bg-warning-bg p-2 text-emphasis text-warning-text" data-testid="kiosk-warning">{w}</span>
          ))}
        </div>
      ) : null}
      <div>
        <Button onClick={onForget}>Forget key</Button>
      </div>
    </div>
  );
}
