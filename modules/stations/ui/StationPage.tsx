import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { archiveStation, loadKeys, loadScans, loadStation, makeKey, revokeKey, saveError, useCanManage, useLoad, useMe } from "./data";
import { paths } from "./paths";
import { ScanTable } from "./ScanTable";
import { Note } from "./StationsList";
import { kindWords, SCREEN_WORDS, whenWords } from "./rules";

/**
 * Station (Detail page): its keys (label, made, last used, refused, Revoke), Make key (the key is
 * shown once, here, and never again), its last 50 scans (refreshed every 5 seconds); Archive.
 */
export function StationPage() {
  const { stationId = "" } = useParams();
  const { business } = useMe();
  const can = useCanManage();
  const navigate = useNavigate();
  const load = useCallback(async () => {
    const station = await loadStation(stationId);
    if (!station) return null;
    const [keys, scans] = await Promise.all([loadKeys(stationId), loadScans({ stationId, limit: 50 })]);
    return { station, keys, scans };
  }, [stationId]);
  const { state, reload, refresh } = useLoad(load, "STATION", "Station", "We couldn't find that station.", 5000);
  const [label, setLabel] = useState("");
  const [shown, setShown] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [confirm, setConfirm] = useState<null | { kind: "archive" } | { kind: "revoke"; id: string; label: string }>(null);

  if (state.status !== "ready") {
    return state.status === "failed" ? (
      <div className="flex flex-col gap-4">
        <ErrorBox error={state.error} />
        <div>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      </div>
    ) : (
      <Note>Loading…</Note>
    );
  }
  const { station, keys, scans } = state.data;
  const archived = !!station.archived_at;

  const make = async () => {
    setBusy(true);
    setError(null);
    const { key, error: e } = await makeKey(station.id, label);
    setBusy(false);
    if (e || !key) return setError(saveError(e, "key", "KEY-MAKE", "Station", business));
    setShown(key);
    setLabel("");
    void refresh();
  };
  const doConfirm = async () => {
    if (!confirm) return;
    setBusy(true);
    const e = confirm.kind === "archive" ? await archiveStation(station.id) : await revokeKey(confirm.id);
    setBusy(false);
    if (e) return setError(saveError(e, confirm.kind === "archive" ? "station" : "key", "STATION-CHANGE", "Station", business));
    setConfirm(null);
    void refresh();
  };

  const keysTab = (
    <div className="flex flex-col gap-4" data-testid="station-keys">
      {error ? <ErrorBox error={error} /> : null}
      {shown ? (
        <div className="flex flex-col gap-2 rounded-control bg-warning-bg p-4 text-body text-warning-text" data-testid="key-once">
          <strong>{SCREEN_WORDS.keyOnce}</strong>
          <code className="break-all text-text" data-testid="key-value">{shown}</code>
          <div className="flex gap-2">
            <Button onClick={() => void navigator.clipboard?.writeText(shown)}>Copy key</Button>
            <Button onClick={() => setShown(null)}>Hide key</Button>
          </div>
        </div>
      ) : null}
      {can && !archived ? (
        <div className="flex flex-wrap items-end gap-4">
          <Field id="key-label" label="Label for the new key" value={label} maxLength={60} onChange={(e) => setLabel(e.target.value)} />
          <Button onClick={() => void make()} disabled={busy}>
            Make key
          </Button>
        </div>
      ) : null}
      {keys.length === 0 ? (
        <Note testId="keys-empty">{can ? SCREEN_WORDS.noKeys : "Only people who manage stations see its keys."}</Note>
      ) : (
        <ListTable head={["Label", "Status", "Made", "Last used", "Refused", ""]}>
          {keys.map((k) => (
            <tr key={k.id} data-testid="key-row">
              <ListCell>{k.label ?? "No label"}</ListCell>
              <ListCell>{k.revoked_at ? <StatusBadge tone="neutral" label="Revoked" /> : <StatusBadge tone="done" label="Live" />}</ListCell>
              <ListCell>{whenWords(k.created_at)}</ListCell>
              <ListCell>{whenWords(k.last_used_at)}</ListCell>
              <ListCell className="text-right">{k.refused_count}</ListCell>
              <ListCell>
                {can && !k.revoked_at ? (
                  <Button onClick={() => setConfirm({ kind: "revoke", id: k.id, label: k.label ?? "this key" })}>Revoke key</Button>
                ) : null}
              </ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );

  return (
    <>
      <DetailPage
        title={station.name}
        testId="screen-station"
        badge={archived ? <StatusBadge tone="neutral" label="Archived" /> : <StatusBadge tone="done" label="In use" />}
        facts={[
          { label: "Place", value: station.place ?? "" },
          { label: "Kind", value: kindWords(station.kind) },
          { label: "Live keys", value: String(keys.filter((k) => !k.revoked_at).length) },
        ]}
        actions={
          <>
            <Button onClick={() => void navigate(paths.stations)}>Back to stations</Button>
            {can && !archived ? <Button onClick={() => setConfirm({ kind: "archive" })}>Archive station</Button> : null}
          </>
        }
        tabs={[
          { id: "keys", label: "Keys", content: keysTab },
          { id: "scans", label: "Last 50 scans", content: scans.length ? <ScanTable rows={scans} show="station" /> : <Note>{SCREEN_WORDS.noScans}</Note> },
        ]}
      />
      {confirm ? (
        <ConfirmDialog
          title={confirm.kind === "archive" ? `Archive ${station.name}?` : `Revoke ${confirm.label}?`}
          message={confirm.kind === "archive" ? "Its keys stop working. Its scans are kept." : "The device with this key stops working at once. You can't undo it."}
          confirmLabel={confirm.kind === "archive" ? "Archive station" : "Revoke key"}
          busyLabel="Saving…"
          busy={busy}
          onConfirm={() => void doConfirm()}
          onCancel={() => setConfirm(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
