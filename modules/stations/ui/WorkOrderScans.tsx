import { useCallback } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { loadScans, useLoad } from "./data";
import { ScanTable } from "./ScanTable";
import { Note } from "./StationsList";
import { SCREEN_WORDS } from "./rules";

/**
 * The "Scans" piece of jobs' Work order page (SPEC "Screens"): the work order's scans, newest first,
 * from stations_work_order_scans_v1. A tech sees only their own; a certification's name only for an
 * admin, the person, or the certifications switch (the view decides). jobs shows it only while the
 * Stations add-on is on.
 */
export function WorkOrderScans({ workOrderId }: { workOrderId: string }) {
  const load = useCallback(() => loadScans({ workOrderId, limit: 100 }), [workOrderId]);
  const { state } = useLoad(load, "WO-SCANS", "Work order", "We couldn't find the scans.", 15000);
  return (
    <section className="flex flex-col gap-4" data-testid="work-order-scans">
      <h2 className="m-0 text-section font-semibold text-text">Scans</h2>
      {state.status === "loading" ? <Note>Loading…</Note> : null}
      {state.status === "failed" ? <ErrorBox error={state.error} /> : null}
      {state.status === "ready" ? (
        state.data.length ? <ScanTable rows={state.data} show="work_order" /> : <Note testId="work-order-scans-empty">{SCREEN_WORDS.noScans}</Note>
      ) : null}
    </section>
  );
}
