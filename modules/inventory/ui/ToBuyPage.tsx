import { useCallback, useState } from "react";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { Link } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { loadBuyLines, loadLocations, loadVendors, useCanBuy, useLoad, type Location, type Vendor } from "./data";
import { Note, SavedNote } from "./parts";
import { paths } from "./paths";
import { LineDialog } from "./ToBuyTab";
import { BUY_STATUS, buyByVendor, buyLineButtons, buyWhat, dateWords, qtyWords, SCREEN_WORDS, type BuyLine } from "./rules";

/** The switch and the heading for received lines (explore-phase5 #18, words approved by the overseer). */
export const RECEIVED_WORDS = { show: "Show received", heading: "Received" } as const;

type Data = { lines: BuyLine[]; vendors: Vendor[]; locations: Location[] };

/**
 * To buy (slice 5.7, SPEC "Slice 5.7"; the shell's Inventory -> To buy menu item, shown with
 * 'buy'): every open line in the shop (requested or ordered, inventory_buy_v1), grouped by
 * vendor, A to Z, then "No vendor yet", so one call to a supplier covers everything. Each row
 * links to its work order. Mark ordered, Mark received and Cancel, only with 'buy' (the database
 * checks again). After Mark received: "Received 3 of BRG-22212."; "Show received" adds the received
 * lines under their own heading (explore-phase5 #18).
 */
export function ToBuyPage() {
  const [showReceived, setShowReceived] = useState(false);
  const [savedWords, setSavedWords] = useState<string | null>(null);
  const load = useCallback(async (): Promise<Data> => {
    const [lines, vendors, locations] = await Promise.all([
      loadBuyLines({ open: true, received: showReceived }),
      loadVendors(),
      loadLocations(),
    ]);
    return { lines, vendors, locations };
  }, [showReceived]);
  const { state, reload, refresh } = useLoad(load, "TO-BUY", "To buy", "We couldn't find the to-buy list.");
  const canBuy = useCanBuy();
  const [asking, setAsking] = useState<{ kind: "order" | "receive" | "cancel"; line: BuyLine } | null>(null);

  if (state.status !== "ready") {
    return (
      <ListPage
        title="To buy"
        testId="screen-to-buy"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : null}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }
  const received = state.data.lines.filter((l) => l.status === "received");
  const groups = [
    ...buyByVendor(state.data.lines),
    ...(showReceived && received.length ? [{ vendorId: "received", name: RECEIVED_WORDS.heading, lines: received }] : []),
  ];
  const wo = (l: BuyLine) => (
    <Link to={paths.workOrder(l.job_id, l.work_order_number)} className="whitespace-nowrap text-text underline underline-offset-4">
      Job {l.job_number}, work order {l.work_order_number}
    </Link>
  );
  const badge = (l: BuyLine) => <StatusBadge tone={BUY_STATUS[l.status].tone} label={BUY_STATUS[l.status].label} />;
  const buttons = (l: BuyLine) => {
    const b = buyLineButtons(l.status, canBuy);
    if (!b.order && !b.receive && !b.cancel) return null;
    return (
      <div className="flex flex-wrap gap-2">
        {b.order ? (
          <Button variant="neutral" data-testid="to-buy-order" onClick={() => setAsking({ kind: "order", line: l })}>
            Mark ordered
          </Button>
        ) : null}
        {b.receive ? (
          <Button variant="neutral" data-testid="to-buy-receive" onClick={() => setAsking({ kind: "receive", line: l })}>
            Mark received
          </Button>
        ) : null}
        {b.cancel ? (
          <Button variant="neutral" data-testid="to-buy-cancel" onClick={() => setAsking({ kind: "cancel", line: l })}>
            Cancel
          </Button>
        ) : null}
      </div>
    );
  };
  const head = ["Part or description", "Qty", "Work order", "Needed by", "Status", ...(canBuy ? [""] : [])];

  return (
    <>
      <ListPage
        title="To buy"
        testId="screen-to-buy"
        search={
          <div className="flex flex-col gap-4">
            {savedWords ? <SavedNote text={savedWords} testId="to-buy-saved" /> : null}
            <CheckboxField id="to-buy-received" label={RECEIVED_WORDS.show} checked={showReceived} onChange={(e) => setShowReceived(e.target.checked)} />
          </div>
        }
        empty={groups.length === 0 ? <Note testId="to-buy-empty">{SCREEN_WORDS.noOpenBuy}</Note> : undefined}
        table={
          <table className="w-full border-collapse text-left text-body">
            <thead>
              <tr>
                {head.map((h, i) => (
                  <th
                    key={`${h}-${i}`}
                    scope="col"
                    className={`sticky top-0 border-b border-border bg-background px-3 py-2 text-note font-semibold text-text-muted ${i === 1 ? "text-right" : ""}`}
                  >
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            {groups.map((g) => (
              <tbody key={g.vendorId ?? "none"} data-testid="to-buy-group">
                <tr>
                  <th colSpan={head.length} scope="colgroup" className="px-3 pb-2 pt-6 text-left text-section font-semibold text-text">
                    {g.name}
                  </th>
                </tr>
                {g.lines.map((l) => (
                  <tr key={l.id} data-testid="to-buy-row">
                    <ListCell>{buyWhat(l)}</ListCell>
                    <ListCell className="text-right">{qtyWords(l.qty, l.unit)}</ListCell>
                    <ListCell>{wo(l)}</ListCell>
                    <ListCell>{l.needed_by ? dateWords(l.needed_by) : ""}</ListCell>
                    <ListCell>{badge(l)}</ListCell>
                    {canBuy ? <ListCell>{buttons(l)}</ListCell> : null}
                  </tr>
                ))}
              </tbody>
            ))}
          </table>
        }
        cards={
          <div className="flex flex-col gap-6">
            {groups.map((g) => (
              <section key={g.vendorId ?? "none"} data-testid="to-buy-group" className="flex flex-col gap-3">
                <h2 className="m-0 text-section font-semibold text-text">{g.name}</h2>
                <ListCards>
                  {g.lines.map((l) => (
                    <ListCard
                      key={l.id}
                      testId="to-buy-card"
                      title={buyWhat(l)}
                      badge={badge(l)}
                      facts={
                        <>
                          <div>{wo(l)}</div>
                          {[qtyWords(l.qty, l.unit), l.needed_by ? `needed by ${dateWords(l.needed_by)}` : ""].filter(Boolean).join(" · ")}
                          {buttons(l)}
                        </>
                      }
                    />
                  ))}
                </ListCards>
              </section>
            ))}
          </div>
        }
      />
      {asking ? (
        <LineDialog
          kind={asking.kind}
          line={asking.line}
          where="To buy"
          vendors={state.data.vendors}
          locations={state.data.locations}
          onSaved={(sentence) => {
            setAsking(null);
            setSavedWords(sentence);
            void refresh();
          }}
          onClose={() => setAsking(null)}
        />
      ) : null}
    </>
  );
}
