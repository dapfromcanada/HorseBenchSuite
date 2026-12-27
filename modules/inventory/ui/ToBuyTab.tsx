import { useCallback, useRef, useState } from "react";
import { useFrame } from "@/components/app/AppFrame";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCard, ListCards } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  db,
  loadBuyLines,
  loadCanRequest,
  loadLocations,
  loadStock,
  loadVendors,
  saveError,
  useCanBuy,
  useLoad,
  useMe,
  type Location,
  type Vendor,
} from "./data";
import { Cell, Note, SavedNote, SmallTable } from "./parts";
import {
  BUY_MESSAGES,
  BUY_STATUS,
  buyAddButton,
  buyLineButtons,
  buyWhat,
  checkCame,
  checkQty,
  dateWords,
  MESSAGES,
  OneAtATime,
  partsFromRows,
  qtyWords,
  receivedWords,
  SCREEN_WORDS,
  type BuyLine,
  type Part,
} from "./rules";

type Data = { lines: BuyLine[]; canRequest: boolean; stock: Part[]; vendors: Vendor[]; locations: Location[] };
type Asking = { kind: "add" } | { kind: "order" | "receive" | "cancel"; line: BuyLine } | null;

/**
 * The Work order page's "To buy" tab (slice 5.7, SPEC "Slice 5.7"), placed by jobs on its Work
 * order page (and on the Job page with work orders off, for work order 1). Jobs renders the tab
 * and shows it only with the inventory add-on on; this is the body.
 *   One row per line: Part or description, Qty, Vendor, Needed by, Status (inventory_buy_v1).
 *   Add: for the people on the work order and planners (inventory_buy_can_request), while the
 *   work order is open or scheduled (inventory_buy_request).
 *   Mark ordered (pick a vendor), Mark received (location and how many came), Cancel: only with
 *   'buy' (inventory_buy_order, inventory_buy_receive, inventory_buy_cancel).
 * The database checks every rule again, with its own words.
 */
export function ToBuyTab({
  workOrderId,
  workOrderNumber,
  jobNumber,
  status,
  onChanged,
}: {
  workOrderId: string;
  workOrderNumber: number;
  jobNumber: number;
  /** The work order's status: open, scheduled, done, cancelled. */
  status: string;
  /** Called after each save (jobs reloads its page quietly: the to_buy warning may change). */
  onChanged: () => void;
}) {
  const load = useCallback(async (): Promise<Data> => {
    const [lines, canRequest, stock, vendors, locations] = await Promise.all([
      loadBuyLines({ workOrderId }),
      loadCanRequest(workOrderId),
      loadStock(),
      loadVendors(),
      loadLocations(),
    ]);
    return { lines, canRequest, stock: partsFromRows(stock), vendors, locations };
  }, [workOrderId]);
  const where = `Job ${jobNumber}, work order ${workOrderNumber}, To buy`;
  const { state, reload, refresh } = useLoad(load, "WO-BUY", where, "We couldn't find this work order's to-buy list.");
  const { layout } = useFrame();
  const canBuy = useCanBuy();
  const [asking, setAsking] = useState<Asking>(null);
  const [savedWords, setSavedWords] = useState<string | null>(null);

  if (state.status === "loading") {
    return (
      <div data-testid="wo-buy">
        <Note>Loading…</Note>
      </div>
    );
  }
  if (state.status === "failed") {
    return (
      <div data-testid="wo-buy" className="flex flex-col gap-4">
        <ErrorBox error={state.error} />
        <div>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      </div>
    );
  }
  const { lines, canRequest, stock, vendors, locations } = state.data;
  const saved = (sentence: string | null = null) => {
    setAsking(null);
    setSavedWords(sentence);
    void refresh();
    onChanged();
  };

  const buttons = (l: BuyLine) => {
    const b = buyLineButtons(l.status, canBuy);
    if (!b.order && !b.receive && !b.cancel) return null;
    return (
      <div className="flex flex-wrap gap-2">
        {b.order ? (
          <Button variant="neutral" data-testid="wo-buy-order" onClick={() => setAsking({ kind: "order", line: l })}>
            Mark ordered
          </Button>
        ) : null}
        {b.receive ? (
          <Button variant="neutral" data-testid="wo-buy-receive" onClick={() => setAsking({ kind: "receive", line: l })}>
            Mark received
          </Button>
        ) : null}
        {b.cancel ? (
          <Button variant="neutral" data-testid="wo-buy-cancel" onClick={() => setAsking({ kind: "cancel", line: l })}>
            Cancel
          </Button>
        ) : null}
      </div>
    );
  };
  const badge = (l: BuyLine) => <StatusBadge tone={BUY_STATUS[l.status].tone} label={BUY_STATUS[l.status].label} />;
  const anyButtons = lines.some((l) => {
    const b = buyLineButtons(l.status, canBuy);
    return b.order || b.receive || b.cancel;
  });

  return (
    <div data-testid="wo-buy" className="flex flex-col gap-6">
      {savedWords ? <SavedNote text={savedWords} testId="wo-buy-saved" /> : null}
      {buyAddButton(status, canRequest) ? (
        <div className="flex flex-wrap gap-3">
          <Button variant="neutral" data-testid="wo-buy-add" onClick={() => setAsking({ kind: "add" })}>
            Add
          </Button>
        </div>
      ) : null}

      {lines.length === 0 ? (
        <Note testId="wo-buy-empty">{SCREEN_WORDS.noBuyLines}</Note>
      ) : layout === "touch" ? (
        <ListCards>
          {lines.map((l) => (
            <ListCard
              key={l.id}
              testId="wo-buy-card"
              title={buyWhat(l)}
              badge={badge(l)}
              facts={
                <>
                  {[qtyWords(l.qty, l.unit), l.vendor_name ?? "", l.needed_by ? `needed by ${dateWords(l.needed_by)}` : ""].filter(Boolean).join(" · ")}
                  {buttons(l)}
                </>
              }
            />
          ))}
        </ListCards>
      ) : (
        <SmallTable head={["Part or description", "Qty", "Vendor", "Needed by", "Status", ...(anyButtons ? [""] : [])]} right={[1]} testId="wo-buy-table">
          {lines.map((l) => (
            <tr key={l.id} data-testid="wo-buy-row">
              <Cell>{buyWhat(l)}</Cell>
              <Cell right>{qtyWords(l.qty, l.unit)}</Cell>
              <Cell>{l.vendor_name ?? ""}</Cell>
              <Cell>{l.needed_by ? dateWords(l.needed_by) : ""}</Cell>
              <Cell>{badge(l)}</Cell>
              {anyButtons ? <Cell>{buttons(l)}</Cell> : null}
            </tr>
          ))}
        </SmallTable>
      )}

      {asking?.kind === "add" ? (
        <AddDialog workOrderId={workOrderId} where={where} stock={stock} onSaved={() => saved()} onClose={() => setAsking(null)} />
      ) : null}
      {asking && asking.kind !== "add" ? (
        <LineDialog
          kind={asking.kind}
          line={asking.line}
          where={where}
          vendors={vendors}
          locations={locations}
          onSaved={saved}
          onClose={() => setAsking(null)}
        />
      ) : null}
    </div>
  );
}

/** Add: a part from the parts list or plain words, how many, needed by, a note. */
function AddDialog({
  workOrderId,
  where,
  stock,
  onSaved,
  onClose,
}: {
  workOrderId: string;
  where: string;
  stock: Part[];
  onSaved: () => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const [itemId, setItemId] = useState("");
  const [words, setWords] = useState("");
  const [qty, setQty] = useState("");
  const [unit, setUnit] = useState("");
  const [neededBy, setNeededBy] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const code = "WO-BUY-ADD";
  const chosen = stock.find((p) => p.id === itemId) ?? null;
  const choices = stock.filter((p) => !p.archived).map((p) => ({ value: p.id, label: `${p.part_number}, ${p.name}` }));

  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    if (!chosen && !words.trim()) {
      setError(makeError(BUY_MESSAGES.pickWhat, `${code}-CHECK`, where, business));
      return;
    }
    const c = checkQty(qty, chosen?.unit ?? "each", chosen?.part_number ?? "");
    // Plain words may be any amount above 0 ("1.5 m of hose"): only "more than 0" applies.
    const n = chosen ? c.qty : Number(qty.trim().replace(",", "."));
    if (chosen ? c.problem : !(n > 0)) {
      setError(makeError(chosen ? (c.problem ?? MESSAGES.moreThanZero) : MESSAGES.moreThanZero, `${code}-CHECK`, where, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("inventory_buy_request", {
        work_order_id: workOrderId,
        item_id: chosen?.id ?? null,
        description: chosen ? null : words.trim(),
        qty: n,
        unit: chosen ? null : unit.trim() || null,
        needed_by: neededBy || null,
        note: note.trim() || null,
      });
      if (e) {
        setError(saveError(e, "line", code, where, business));
        return;
      }
      onSaved();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, where, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <ConfirmDialog
      title="Add to buy"
      message={
        <div className="flex flex-col gap-4" data-testid="wo-buy-add-dialog">
          <Note>{SCREEN_WORDS.buyHow}</Note>
          <SelectField id="buy-part" label="Part" placeholder="Not in the parts list" options={choices} value={itemId} onChange={(e) => setItemId(e.target.value)} />
          {chosen ? null : <Field id="buy-words" label="What's needed" value={words} onChange={(e) => setWords(e.target.value)} />}
          <Field
            id="buy-qty"
            label={chosen && chosen.unit !== "each" ? `Quantity (${chosen.unit})` : "Quantity"}
            inputMode="decimal"
            value={qty}
            onChange={(e) => setQty(e.target.value)}
          />
          {chosen ? null : <Field id="buy-unit" label="Unit (optional)" value={unit} onChange={(e) => setUnit(e.target.value)} />}
          <Field id="buy-needed-by" label="Needed by (optional)" type="date" value={neededBy} onChange={(e) => setNeededBy(e.target.value)} />
          <Field id="buy-note" label="Note (optional)" value={note} onChange={(e) => setNote(e.target.value)} />
        </div>
      }
      confirmLabel="Add"
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}

/** Mark ordered (a vendor, optional), Mark received (location for a part; how many came), Cancel. */
export function LineDialog({
  kind,
  line,
  where,
  vendors,
  locations,
  onSaved,
  onClose,
}: {
  kind: "order" | "receive" | "cancel";
  line: BuyLine;
  where: string;
  vendors: Vendor[];
  locations: Location[];
  /** After Mark received: "Received 3 of BRG-22212." (explore-phase5 #18); otherwise null. */
  onSaved: (sentence: string | null) => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const active = locations.filter((l) => !l.archived);
  const [vendorId, setVendorId] = useState(line.vendor_id ?? "");
  const [locationId, setLocationId] = useState(active[0]?.id ?? "");
  const [came, setCame] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const code = `WO-BUY-${kind.toUpperCase()}`;
  const what = `${buyWhat(line)}, ${qtyWords(line.qty, line.unit)}`;

  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    let call: Promise<{ error: { message: string; code?: string } | null }>;
    let sentence: string | null = null;
    if (kind === "order") {
      call = Promise.resolve(db().rpc("inventory_buy_order", { line_id: line.id, vendor_id: vendorId || null }));
    } else if (kind === "receive") {
      if (line.item_id && !locationId) {
        setError(makeError(active.length ? SCREEN_WORDS.chooseLocation : MESSAGES.noLocation, `${code}-CHECK`, where, business));
        return;
      }
      const c = checkCame(came, line);
      if (c.problem) {
        setError(makeError(c.problem, `${code}-CHECK`, where, business));
        return;
      }
      call = Promise.resolve(
        db().rpc("inventory_buy_receive", { line_id: line.id, location_id: line.item_id ? locationId : null, qty: c.qty }),
      );
      sentence = receivedWords(line, c.qty);
    } else {
      call = Promise.resolve(db().rpc("inventory_buy_cancel", { line_id: line.id }));
    }
    setBusy(true);
    try {
      const { error: e } = await call;
      if (e) {
        setError(saveError(e, "line", code, where, business));
        return;
      }
      onSaved(sentence);
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, where, business));
    } finally {
      setBusy(false);
    }
  };

  const title = kind === "order" ? "Mark ordered" : kind === "receive" ? "Mark received" : "Cancel this line?";
  return (
    <ConfirmDialog
      title={title}
      message={
        <div className="flex flex-col gap-4" data-testid={`wo-buy-${kind}-dialog`}>
          <Note>{what}</Note>
          {kind === "order" ? (
            <SelectField
              id="buy-vendor"
              label="Vendor (optional)"
              placeholder={SCREEN_WORDS.noVendorYet}
              options={vendors.filter((v) => !v.archived || v.id === line.vendor_id).map((v) => ({ value: v.id, label: v.name }))}
              value={vendorId}
              onChange={(e) => setVendorId(e.target.value)}
            />
          ) : null}
          {kind === "receive" && line.item_id ? (
            <>
              <Note>{SCREEN_WORDS.receiveHow}</Note>
              <SelectField
                id="buy-location"
                label="Into"
                placeholder="Choose a location"
                options={active.map((l) => ({ value: l.id, label: l.name }))}
                value={locationId}
                onChange={(e) => setLocationId(e.target.value)}
              />
            </>
          ) : null}
          {kind === "receive" ? (
            <Field
              id="buy-came"
              label={`How many came (blank: all ${qtyWords(line.qty, line.unit)})`}
              inputMode="decimal"
              value={came}
              onChange={(e) => setCame(e.target.value)}
            />
          ) : null}
        </div>
      }
      confirmLabel={kind === "order" ? "Mark ordered" : kind === "receive" ? "Mark received" : "Cancel line"}
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
