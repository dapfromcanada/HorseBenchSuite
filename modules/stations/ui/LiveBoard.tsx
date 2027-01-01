import { useCallback } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { useFrame } from "@/components/app/AppFrame";
import { loadLive, useLoad } from "./data";
import { Note } from "./StationsList";
import { SCREEN_WORDS, whenWords } from "./rules";

/**
 * Live board (Dashboard): one number card (people working now), then who is started on what right
 * now (their last scan there is a start), with warnings. Refreshes every 5 seconds.
 */
export function LiveBoard() {
  const { layout } = useFrame();
  const load = useCallback(() => loadLive(), []);
  const { state } = useLoad(load, "LIVE", "Live board", "We couldn't find the live board.", 5000);

  let body: React.ReactNode;
  if (state.status === "loading") body = <Note>Loading…</Note>;
  else if (state.status === "failed") body = <ErrorBox error={state.error} />;
  else if (state.data.length === 0) body = <Note testId="live-empty">{SCREEN_WORDS.nobodyWorking}</Note>;
  else {
    const rows = state.data;
    const warn = (ws: string[]) => ws.map((w) => <span key={w} className="block text-note text-warning-text">{w}</span>);
    body =
      layout === "touch" ? (
        <ListCards>
          {rows.map((r) => (
            <ListCard key={r.person_id + r.work_order_id} testId="live-card" title={r.person_name ?? ""}
              facts={<>{[`Job ${r.work_order_code ?? ""}`, r.station_name, `since ${whenWords(r.started_at)}`].join(" · ")}{warn(r.warnings)}</>} />
          ))}
        </ListCards>
      ) : (
        <ListTable head={["Person", "Work order", "Station", "Started", "Warnings"]}>
          {rows.map((r) => (
            <tr key={r.person_id + r.work_order_id} data-testid="live-row">
              <ListCell>{r.person_name ?? ""}</ListCell>
              <ListCell>{r.work_order_code ? `Job ${r.work_order_code}` : ""}</ListCell>
              <ListCell>{r.station_name}</ListCell>
              <ListCell>{whenWords(r.started_at)}</ListCell>
              <ListCell>{warn(r.warnings)}</ListCell>
            </tr>
          ))}
        </ListTable>
      );
  }
  const count = state.status === "ready" ? new Set(state.data.map((r) => r.person_id)).size : null;
  return (
    <div className="flex flex-col gap-6" data-testid="screen-live-board">
      <h1 className="m-0 text-title font-semibold text-text">Live board</h1>
      <div className="flex flex-wrap gap-4">
        <div className="flex flex-col gap-1 rounded-card border border-border bg-surface p-4" data-testid="live-count">
          <span className="text-note text-text-muted">People working now</span>
          <span className="text-title font-semibold text-text">{count ?? "–"}</span>
        </div>
      </div>
      {body}
    </div>
  );
}
