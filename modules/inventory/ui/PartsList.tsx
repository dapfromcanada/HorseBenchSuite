import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { useFrame } from "@/components/app/AppFrame";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { Button } from "@/components/ui/button";
import { loadStock, useLoad, useMe } from "./data";
import { Note, PartBadges } from "./parts";
import { paths } from "./paths";
import { categoryWords, filterParts, moneyWords, partsFromRows, qtyWords, SCREEN_WORDS, showsPrices, type Part } from "./rules";

/**
 * Parts (SPEC "Screens": List page). Search by number, name or barcode (a scanner types into the
 * box and presses Enter: one exact match opens that part); category filter; "Show archived";
 * "Low" and "Out" badges (rules.ts stockState); on hand and allocated, added up over the
 * locations; price (only when the database gives it: not to a tech with the switch off). Import parts and Add part (Admin and office). On touch: one card per part.
 */
export function PartsList() {
  const me = useMe();
  const { layout } = useFrame();
  const navigate = useNavigate();
  const load = useCallback(async () => partsFromRows(await loadStock()), []);
  const { state, reload } = useLoad(load, "PARTS-LIST", "Parts", "We couldn't find the parts.");

  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("");
  const [showArchived, setShowArchived] = useState(false);

  const view = useMemo(() => {
    if (state.status !== "ready") return null;
    const categories = [...new Set(state.data.map((p) => p.category ?? "").filter(Boolean))].sort();
    return { categories, rows: filterParts(state.data, { search, category, showArchived }), any: state.data.length > 0 };
  }, [state, search, category, showArchived]);

  const add = me.canChange ? (
    <>
      <Button variant="neutral" onClick={() => void navigate(paths.importParts)}>
        Import parts
      </Button>
      <Button variant="main" onClick={() => void navigate(paths.addPart)}>
        Add part
      </Button>
    </>
  ) : null;

  if (state.status !== "ready" || !view) {
    return (
      <ListPage
        title="Parts"
        testId="screen-parts"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : null}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  // A scanner types the barcode and Enter: one exact match opens that part.
  const onKey = (e: React.KeyboardEvent) => {
    if (e.key !== "Enter") return;
    const t = search.trim().toLowerCase();
    const hit = view.rows.filter((p) => (p.barcode ?? "").toLowerCase() === t || p.part_number.toLowerCase() === t);
    if (hit.length === 1) void navigate(paths.part(hit[0]!.id));
  };

  const link = (p: Part) => (
    <Link to={paths.part(p.id)} className="whitespace-nowrap text-text underline underline-offset-4">
      {p.part_number}
    </Link>
  );

  const filters = (
    <>
      <SelectField
        id="parts-category"
        label="Category"
        placeholder="All categories"
        options={view.categories.map((c) => ({ value: c, label: categoryWords(c) }))}
        value={category}
        onChange={(e) => setCategory(e.target.value)}
      />
      <CheckboxField id="parts-archived" label="Show archived" checked={showArchived} onChange={(e) => setShowArchived(e.target.checked)} />
    </>
  );
  const searchLabel = "Search by part number, name or barcode";
  const searchRow = (
    <div onKeyDown={onKey}>
      {layout === "touch" ? (
        <div className="flex flex-col gap-4">
          <SearchRow id="parts-search" value={search} onChange={setSearch} label={searchLabel} />
          <div className="flex flex-wrap items-end gap-4">{filters}</div>
        </div>
      ) : (
        <SearchRow id="parts-search" value={search} onChange={setSearch} label={searchLabel}>
          {filters}
        </SearchRow>
      )}
    </div>
  );

  const empty = !view.any ? (
    <Note testId="parts-empty">{SCREEN_WORDS.noParts}</Note>
  ) : view.rows.length === 0 ? (
    <Note testId="parts-empty">{SCREEN_WORDS.noMatch}</Note>
  ) : undefined;

  // No price column when the database gave none (a tech, with "Techs can see part prices" off).
  const prices = showsPrices(view.rows);
  const head = ["Part number", "Status", "Name", "Category", "On hand", "Allocated", ...(prices ? ["Price ($)"] : [])];
  const right = new Set([4, 5, 6]);

  return (
    <ListPage
      title="Parts"
      testId="screen-parts"
      actions={add}
      search={searchRow}
      empty={empty}
      table={
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              {head.map((h, i) => (
                <th
                  key={h}
                  scope="col"
                  className={`sticky top-0 border-b border-border bg-background px-3 py-2 text-note font-semibold text-text-muted ${right.has(i) ? "text-right" : ""}`}
                >
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {view.rows.map((p) => (
              <tr key={p.id} data-testid="part-row">
                <ListCell>{link(p)}</ListCell>
                <ListCell>
                  <PartBadges part={p} />
                </ListCell>
                <ListCell>{p.name}</ListCell>
                <ListCell>{categoryWords(p.category ?? "")}</ListCell>
                <ListCell className="text-right">{qtyWords(p.onHand, p.unit)}</ListCell>
                <ListCell className="text-right">{p.allocated ? qtyWords(p.allocated, p.unit) : ""}</ListCell>
                {prices ? <ListCell className="text-right">{moneyWords(p.price_cents)}</ListCell> : null}
              </tr>
            ))}
          </tbody>
        </table>
      }
      cards={
        <ListCards>
          {view.rows.map((p) => (
            <ListCard
              key={p.id}
              testId="part-card"
              title={link(p)}
              badge={<PartBadges part={p} />}
              facts={
                <>
                  <div className="text-text">{p.name}</div>
                  {[`On hand ${qtyWords(p.onHand, p.unit)}`, p.allocated ? `allocated ${qtyWords(p.allocated, p.unit)}` : "", p.price_cents === null ? "" : `$${moneyWords(p.price_cents)}`]
                    .filter(Boolean)
                    .join(" · ")}
                </>
              }
            />
          ))}
        </ListCards>
      }
    />
  );
}
