import { useCallback, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  db,
  loadJobMoves,
  loadJobNumbers,
  loadLocations,
  loadMoves,
  loadPeople,
  loadStock,
  loadTimeZone,
  saveError,
  useCanStock,
  useLoad,
  useMe,
  type Location,
  type Move,
} from "./data";
import { Cell, Note, NotReady, PartBadges, SavedNote, ShelfNote, SmallTable } from "./parts";
import { paths } from "./paths";
import {
  canMoveStock,
  categoryWords,
  dateWords,
  historyLines,
  jobParts,
  moneyWords,
  movedWords,
  MOVE_WORDS,
  moveQtyWords,
  OneAtATime,
  partActions,
  partsFromRows,
  productionWords,
  qtyWords,
  SCREEN_WORDS,
  shopDay,
  UNITS,
  type Part,
} from "./rules";
import { MoveStockDialog } from "./MoveStockDialog";
import { StockDialog } from "./StockDialog";

type Data = {
  part: Part;
  locations: Location[];
  /** Jobs holding some of this part now: still allocated (allocated - used - returned). */
  onJobs: Array<{ jobId: string; number: number | null; holding: number }>;
  moves: Move[];
  jobs: Map<string, { number: number; status: string }>;
  people: Map<string, string>;
  timeZone: string;
};

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/**
 * Part (SPEC "Screens": Detail page). Title "SK-220" with its badge (Out, Low or Archived); side
 * panel: name, category, unit, cost, price, barcode, reorder level, on hand. Tabs:
 *   On hand  per location (on hand, allocated), the "Count this part" warning when stock went
 *            below zero (the view's words), and the jobs holding some of it now
 *   History  every move, newest first: day, what, quantity (as it changes on hand), location,
 *            job, who, reason
 * Buttons (Admin and office): Archive (asks), Edit, Count, Receive (the main button); an archived
 * part offers only Bring back (no question; Derek X9, 2026-12-18), as customers do.
 * A tech sees the page read-only.
 */
export function PartPage() {
  const { partId = "" } = useParams();
  const load = useCallback(async (): Promise<Data | null> => {
    const [stock, locations, jobMoves, moves, people, timeZone] = await Promise.all([
      loadStock(partId),
      loadLocations(),
      loadJobMoves({ itemId: partId }),
      loadMoves(partId),
      loadPeople(),
      loadTimeZone(),
    ]);
    const part = partsFromRows(stock)[0];
    if (!part) return null;
    const byJob = new Map<string, typeof jobMoves>();
    for (const m of jobMoves) byJob.set(m.job_id, [...(byJob.get(m.job_id) ?? []), m]);
    const jobs = await loadJobNumbers([...byJob.keys()]);
    const onJobs = [...byJob]
      .map(([jobId, ms]) => ({ jobId, number: jobs.get(jobId)?.number ?? null, holding: jobParts(ms).parts[0]?.holding ?? 0 }))
      .filter((j) => j.holding > 0)
      .sort((a, b) => (a.number ?? 0) - (b.number ?? 0));
    return { part, locations, onJobs, moves, jobs, people, timeZone };
  }, [partId]);
  const { state, reload, refresh } = useLoad(load, "PART-PAGE", "Part", "We couldn't find that part.");
  if (state.status !== "ready") return <NotReady title="Part" testId="screen-part" state={state} reload={() => void reload()} />;
  return <PartView data={state.data} refresh={() => void refresh()} />;
}

function PartView({ data, refresh }: { data: Data; refresh: () => void }) {
  const { part, locations } = data;
  const me = useMe();
  const canStock = useCanStock();
  const navigate = useNavigate();
  const [dialog, setDialog] = useState<null | "receive" | "count" | "archive" | "move">(null);
  // After a Move stock took the "from" location below zero: the database's sentence (slice 5.8).
  const [shelf, setShelf] = useState<string | null>(null);
  // After a count (explore-phase5 #8): "Counted. 18 at Shop; the flag is cleared."
  const [saved, setSaved] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [backError, setBackError] = useState<AppError | null>(null);
  const title = part.part_number;
  const unit = UNITS.find((u) => u.value === part.unit)?.label ?? part.unit;
  const locationName = (id: string | null) => locations.find((l) => l.id === id)?.name ?? "";

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  // Archive (from its dialog, errors shown there) or Bring back (straight from the page).
  const archive = async (on: boolean) => {
    if (busy) return;
    setBusy(true);
    const show = on ? setError : setBackError;
    const code = on ? "PART-ARCHIVE" : "PART-BRING-BACK";
    show(null);
    try {
      const { error: e } = await db().from("inventory_items").update({ archived: on }).eq("id", part.id);
      if (e) {
        show(saveError(e, "part", code, title, me.business));
        return;
      }
      setDialog(null);
      refresh();
    } catch {
      show(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, title, me.business));
    } finally {
      setBusy(false);
    }
  };
  const can = new Set(partActions({ archived: part.archived, canChange: me.canChange, canStock }));
  const canMove = canMoveStock({ archived: part.archived, canStock });

  const onHand = (
    <div className="flex flex-col gap-6">
      {part.warning ? (
        <p data-testid="part-warning" className="m-0 rounded-card border border-danger-text bg-danger-bg p-4 text-body font-medium text-danger-text">
          {part.warning}
        </p>
      ) : null}
      {part.places.length ? (
        <SmallTable head={["Location", "On hand", "Allocated"]} right={[1, 2]} testId="part-places">
          {part.places.map((p) => (
            <tr key={p.locationId} data-testid="part-place">
              <Cell>
                {p.name}
                {p.warning ? (
                  <span data-testid="part-place-flag" className="ml-2 font-medium text-danger-text">
                    {SCREEN_WORDS.countThisPart}
                  </span>
                ) : null}
              </Cell>
              <Cell right>{qtyWords(p.onHand, part.unit)}</Cell>
              <Cell right>{p.allocated ? qtyWords(p.allocated, part.unit) : ""}</Cell>
            </tr>
          ))}
        </SmallTable>
      ) : (
        <Note testId="part-no-stock">{SCREEN_WORDS.noHistory}</Note>
      )}
      <div className="flex flex-col gap-2">
        <h2 className="m-0 text-section font-semibold text-text">Allocated to jobs</h2>
        {data.onJobs.length ? (
          <SmallTable head={["Job", "Allocated"]} right={[1]} testId="part-jobs">
            {data.onJobs.map((j) => (
              <tr key={j.jobId} data-testid="part-job">
                <Cell>
                  <Link to={paths.job(j.jobId)} className="text-text underline underline-offset-4">
                    {j.number === null ? "Job" : `Job ${j.number}`}
                  </Link>
                </Cell>
                <Cell right>{qtyWords(j.holding, part.unit)}</Cell>
              </tr>
            ))}
          </SmallTable>
        ) : (
          <Note>None</Note>
        )}
      </div>
    </div>
  );

  const history = data.moves.length ? (
    <SmallTable head={["Day", "What", "Quantity", "Location", "Job", "By", "Reason"]} right={[2]} testId="part-history">
      {historyLines(data.moves, locationName).map(({ key, move: m, moved }) => {
        const job = m.job_id ? data.jobs.get(m.job_id) : undefined;
        return (
          <tr key={key} data-testid="part-move">
            <Cell nowrap>{dateWords(shopDay(m.at, data.timeZone))}</Cell>
            <Cell>
              {moved
                ? movedWords(m.qty, part.unit, moved.from, moved.to)
                : m.needs_review
                  ? `${MOVE_WORDS[m.kind]} (needs review)`
                  : MOVE_WORDS[m.kind]}
            </Cell>
            <Cell right>{moved ? "" : moveQtyWords(m.kind, m.qty, part.unit)}</Cell>
            <Cell>{moved ? "" : locationName(m.location_id)}</Cell>
            <Cell>
              {m.job_id ? (
                <Link to={paths.job(m.job_id)} className="text-text underline underline-offset-4">
                  {job ? `Job ${job.number}` : "Job"}
                </Link>
              ) : (productionWords(m) ?? null)}
            </Cell>
            <Cell>{m.by_user_id ? (data.people.get(m.by_user_id) ?? "") : ""}</Cell>
            <Cell>{productionWords(m) ? "" : (m.reason ?? "")}</Cell>
          </tr>
        );
      })}
    </SmallTable>
  ) : (
    <Note testId="part-no-history">{SCREEN_WORDS.noHistory}</Note>
  );

  return (
    <>
      <DetailPage
        title={title}
        badge={<PartBadges part={part} />}
        testId="screen-part"
        actions={
          can.size || canMove ? (
            <>
              {can.has("bringBack") ? (
                <Button variant="main" disabled={busy} onClick={() => void gate.current.run(() => archive(false))}>
                  Bring back
                </Button>
              ) : null}
              {can.has("archive") ? (
                <Button
                  variant="neutral"
                  onClick={() => {
                    setError(null);
                    setDialog("archive");
                  }}
                >
                  Archive
                </Button>
              ) : null}
              {can.has("edit") ? (
                <Button variant="neutral" onClick={() => void navigate(paths.editPart(part.id))}>
                  Edit
                </Button>
              ) : null}
              {canMove ? (
                <Button variant="neutral" onClick={() => setDialog("move")}>
                  Move stock
                </Button>
              ) : null}
              {can.has("count") ? (
                <Button variant="neutral" onClick={() => setDialog("count")}>
                  Count
                </Button>
              ) : null}
              {can.has("receive") ? (
                <Button variant="main" onClick={() => setDialog("receive")}>
                  Receive
                </Button>
              ) : null}
            </>
          ) : null
        }
        facts={[
          { label: "Name", value: part.name },
          { label: "Category", value: dash(categoryWords(part.category ?? "")) },
          { label: "Unit", value: unit },
          { label: "On hand", value: <span data-testid="part-on-hand">{qtyWords(part.onHand, part.unit)}</span> },
          { label: "Reorder level", value: qtyWords(part.reorder_level, part.unit) },
          // Only what the database gives this person: a tech never gets cost, and price only
          // when the admin's switch "Techs can see part prices" is on.
          ...(part.cost_cents === null ? [] : [{ label: "Cost", value: `$${moneyWords(part.cost_cents)}` }]),
          ...(part.price_cents === null ? [] : [{ label: "Price", value: `$${moneyWords(part.price_cents)}` }]),
          { label: "Barcode", value: dash(part.barcode) },
        ]}
        tabs={[
          { id: "on-hand", label: "On hand", content: onHand },
          { id: "history", label: "History", content: history },
        ]}
      />
      {shelf ? (
        <div className="mt-6">
          <ShelfNote text={shelf} />
        </div>
      ) : null}
      {saved ? (
        <div className="mt-6">
          <SavedNote text={saved} testId="part-saved" />
        </div>
      ) : null}
      {backError ? (
        <div className="mt-6" data-testid="part-bring-back-error">
          <ErrorBox error={backError} />
        </div>
      ) : null}
      {dialog === "receive" || dialog === "count" ? (
        <StockDialog
          kind={dialog}
          part={part}
          locations={locations}
          onSaved={(sentence) => {
            setDialog(null);
            setShelf(null);
            setSaved(sentence);
            refresh();
          }}
          onClose={() => setDialog(null)}
        />
      ) : null}
      {dialog === "move" ? (
        <MoveStockDialog
          part={part}
          locations={locations}
          onSaved={(sentence) => {
            setDialog(null);
            setSaved(null);
            setShelf(sentence);
            refresh();
          }}
          onClose={() => setDialog(null)}
        />
      ) : null}
      {dialog === "archive" ? (
        <ConfirmDialog
          title={`Archive ${part.part_number}?`}
          message={<span>{SCREEN_WORDS.archive}</span>}
          confirmLabel="Archive"
          cancelLabel="Keep it"
          busyLabel="Archiving…"
          busy={busy}
          onConfirm={() => void gate.current.run(() => archive(true))}
          onCancel={() => setDialog(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
