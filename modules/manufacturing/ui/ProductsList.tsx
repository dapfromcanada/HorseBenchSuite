import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ListCard, ListCards, ListCell, ListPage } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { loadPlanning, useCanPlan, useLoad } from "./data";
import { paths } from "./paths";
import { countBy } from "./rules";
import { Note, NotReady, Th } from "./shared";

/**
 * Products (SPEC "Screens": List page, /m/manufacturing; also the setup step's screen): each
 * product with the parts in its bill, its steps and its open orders. Add product (planners).
 * Production orders is one click away (the second button).
 */
export function ProductsList() {
  const canPlan = useCanPlan();
  const navigate = useNavigate();
  const load = useCallback(() => loadPlanning(), []);
  const { state, reload } = useLoad(load, "MFG-PRODUCTS", "Products", "We couldn't find the products.");
  const [search, setSearch] = useState("");
  const [showArchived, setShowArchived] = useState(false);

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    const { products, lines, steps, parts, orders } = state.data;
    const part = new Map(parts.map((p) => [p.id, p]));
    const nLines = countBy(lines, (l) => l.product_id);
    const nSteps = countBy(steps, (s) => s.product_id);
    const nOpen = countBy(
      orders.filter((o) => o.status === "planned" || o.status === "started"),
      (o) => o.product_id,
    );
    const t = search.trim().toLowerCase();
    return products
      .map((p) => ({
        ...p,
        number: part.get(p.part_id)?.part_number ?? "",
        name: part.get(p.part_id)?.name ?? "",
        lines: nLines.get(p.id) ?? 0,
        steps: nSteps.get(p.id) ?? 0,
        open: nOpen.get(p.id) ?? 0,
      }))
      .filter((p) => showArchived || !p.archived_at)
      .filter((p) => !t || p.number.toLowerCase().includes(t) || p.name.toLowerCase().includes(t))
      .sort((a, b) => a.number.localeCompare(b.number));
  }, [state, search, showArchived]);

  const actions = (
    <>
      <Button variant="neutral" onClick={() => void navigate(paths.orders)}>
        See production orders
      </Button>
      {canPlan ? (
        <Button variant="main" onClick={() => void navigate(paths.addProduct)}>
          Add product
        </Button>
      ) : null}
    </>
  );

  if (state.status !== "ready") {
    return (
      <ListPage
        title="Products"
        testId="screen-mfg-products"
        actions={actions}
        table={null}
        cards={null}
        empty={<NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} />}
      />
    );
  }

  const link = (p: { id: string; number: string }) => (
    <Link to={paths.product(p.id)} className="whitespace-nowrap text-text underline underline-offset-4">
      {p.number}
    </Link>
  );
  const badge = (p: { archived_at: string | null; lines: number }) =>
    p.archived_at ? (
      <StatusBadge tone="neutral" label="Archived" />
    ) : p.lines === 0 ? (
      <StatusBadge tone="todo" label="No parts yet" />
    ) : (
      <StatusBadge tone="done" label="Ready" />
    );

  const empty =
    state.data.products.length === 0 ? (
      <Note testId="mfg-products-empty">No products yet. Add a product: pick a part you make here, then add its parts and steps.</Note>
    ) : rows.length === 0 ? (
      <Note testId="mfg-products-empty">No products match.</Note>
    ) : undefined;

  return (
    <ListPage
      title="Products"
      testId="screen-mfg-products"
      actions={actions}
      search={
        <SearchRow id="mfg-search" value={search} onChange={setSearch} label="Search by part number or name">
          <CheckboxField id="mfg-archived" label="Show archived" checked={showArchived} onChange={(e) => setShowArchived(e.target.checked)} />
        </SearchRow>
      }
      empty={empty}
      table={
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              <Th>Product</Th>
              <Th>Status</Th>
              <Th>Name</Th>
              <Th right>Parts in bill</Th>
              <Th right>Steps</Th>
              <Th right>Open orders</Th>
            </tr>
          </thead>
          <tbody>
            {rows.map((p) => (
              <tr key={p.id} data-testid="mfg-product-row">
                <ListCell>{link(p)}</ListCell>
                <ListCell>{badge(p)}</ListCell>
                <ListCell>{p.name}</ListCell>
                <ListCell className="text-right">{p.lines}</ListCell>
                <ListCell className="text-right">{p.steps}</ListCell>
                <ListCell className="text-right">{p.open}</ListCell>
              </tr>
            ))}
          </tbody>
        </table>
      }
      cards={
        <ListCards>
          {rows.map((p) => (
            <ListCard
              key={p.id}
              testId="mfg-product-card"
              title={link(p)}
              badge={badge(p)}
              facts={
                <>
                  <div className="text-text">{p.name}</div>
                  {`${p.lines} parts · ${p.steps} steps · ${p.open} open orders`}
                </>
              }
            />
          ))}
        </ListCards>
      }
    />
  );
}
