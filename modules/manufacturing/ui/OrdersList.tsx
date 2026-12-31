import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ListCard, ListCards, ListCell, ListPage } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { loadOrders, useLoad, type OrderRow } from "./data";
import { paths } from "./paths";
import { dateWords, filterOrders, qtyWords } from "./rules";
import { Note, NotReady, OrderBadge, Th } from "./shared";

const FILTERS = [
  { value: "planned", label: "Planned" },
  { value: "started", label: "Started" },
  { value: "done", label: "Done" },
  { value: "cancelled", label: "Cancelled" },
  { value: "all", label: "All" },
];

/** Production orders (List page): number, status, product, due, qty, a short-parts flag; status filter (open by default). */
export function OrdersList() {
  const navigate = useNavigate();
  const load = useCallback(() => loadOrders(), []);
  const { state, reload } = useLoad(load, "MFG-ORDERS", "Production orders", "We couldn't find the orders.");
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    const t = search.trim().toLowerCase();
    return filterOrders(state.data, status).filter(
      (o) => !t || String(o.number).includes(t) || (o.product_part_number ?? "").toLowerCase().includes(t) || (o.product_name ?? "").toLowerCase().includes(t),
    );
  }, [state, search, status]);

  const actions = (
    <Button onClick={() => void navigate(paths.products)}>See products</Button>
  );
  if (state.status !== "ready") {
    return (
      <ListPage
        title="Production orders"
        testId="screen-mfg-orders"
        actions={actions}
        table={null}
        cards={null}
        empty={<NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} />}
      />
    );
  }

  const link = (o: OrderRow) => (
    <Link to={paths.order(o.id)} className="whitespace-nowrap text-text underline underline-offset-4">
      {o.number}
    </Link>
  );
  const short = (o: OrderRow) => (o.short_parts ? <StatusBadge tone="danger" label={`${o.short_parts} short`} testId="order-short" /> : null);
  const empty =
    state.data.length === 0 ? (
      <Note testId="mfg-orders-empty">No production orders yet. Open a product and press New order.</Note>
    ) : rows.length === 0 ? (
      <Note testId="mfg-orders-empty">No orders match.</Note>
    ) : undefined;

  return (
    <ListPage
      title="Production orders"
      testId="screen-mfg-orders"
      actions={actions}
      search={
        <SearchRow id="mfg-orders-search" value={search} onChange={setSearch} label="Search by order number or product">
          <SelectField id="mfg-orders-status" label="Status" placeholder="Open (planned and started)" options={FILTERS} value={status} onChange={(e) => setStatus(e.target.value)} />
        </SearchRow>
      }
      empty={empty}
      table={
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              <Th>Order</Th>
              <Th>Status</Th>
              <Th>Product</Th>
              <Th>Due</Th>
              <Th right>Qty</Th>
              <Th>Short parts</Th>
            </tr>
          </thead>
          <tbody>
            {rows.map((o) => (
              <tr key={o.id} data-testid="mfg-order-row">
                <ListCell>{link(o)}</ListCell>
                <ListCell>
                  <OrderBadge status={o.status} />
                </ListCell>
                <ListCell>{`${o.product_part_number ?? ""} · ${o.product_name ?? ""}`}</ListCell>
                <ListCell>{dateWords(o.due_on)}</ListCell>
                <ListCell className="text-right">{qtyWords(o.qty)}</ListCell>
                <ListCell>{short(o)}</ListCell>
              </tr>
            ))}
          </tbody>
        </table>
      }
      cards={
        <ListCards>
          {rows.map((o) => (
            <ListCard
              key={o.id}
              testId="mfg-order-card"
              title={link(o)}
              badge={<OrderBadge status={o.status} />}
              facts={
                <>
                  <div className="text-text">{`${o.product_part_number ?? ""} · ${o.product_name ?? ""}`}</div>
                  {[`Qty ${qtyWords(o.qty)}`, o.due_on ? `due ${dateWords(o.due_on)}` : "", o.short_parts ? `${o.short_parts} short` : ""].filter(Boolean).join(" · ")}
                </>
              }
            />
          ))}
        </ListCards>
      }
    />
  );
}
