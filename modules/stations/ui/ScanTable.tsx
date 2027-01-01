import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { useFrame } from "@/components/app/AppFrame";
import type { ScanRow } from "./data";
import { actionWords, resultWords, whenWords } from "./rules";

/** Scans as a table (desktop) or cards (touch): time, result, person, action, work order or station, warnings. */
export function ScanTable({ rows, show }: { rows: ScanRow[]; show: "work_order" | "station" }) {
  const { layout } = useFrame();
  const where = (s: ScanRow) => (show === "work_order" ? (s.work_order_code ? `Job ${s.work_order_code}` : "") : s.station_name);
  const badge = (s: ScanRow) => <StatusBadge tone={s.result === "ok" ? "done" : "danger"} label={resultWords(s.result)} />;
  const warnings = (s: ScanRow) =>
    s.warnings.map((w) => (
      <span key={w} className="block text-note text-warning-text">
        {w}
      </span>
    ));
  if (layout === "touch") {
    return (
      <ListCards>
        {rows.map((s) => (
          <ListCard key={s.scan_id} testId="scan-card" title={`${actionWords(s.action)}: ${s.person_name ?? s.badge_code}`} badge={badge(s)}
            facts={<>{[whenWords(s.scanned_at), where(s)].filter(Boolean).join(" · ")}{warnings(s)}</>} />
        ))}
      </ListCards>
    );
  }
  return (
    <ListTable head={["Time", "Result", "Person", "Action", show === "work_order" ? "Station" : "Work order", "Warnings"]}>
      {rows.map((s) => (
        <tr key={s.scan_id} data-testid="scan-row">
          <ListCell>{whenWords(s.scanned_at)}</ListCell>
          <ListCell>{badge(s)}</ListCell>
          <ListCell>{s.person_name ?? s.badge_code}</ListCell>
          <ListCell>{actionWords(s.action)}</ListCell>
          <ListCell>{show === "work_order" ? s.station_name : s.work_order_code ? `Job ${s.work_order_code}` : ""}</ListCell>
          <ListCell>{warnings(s)}</ListCell>
        </tr>
      ))}
    </ListTable>
  );
}
