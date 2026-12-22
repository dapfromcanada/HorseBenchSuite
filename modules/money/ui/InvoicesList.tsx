import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { Button } from "@/components/ui/button";
import { dateWords, db, INVOICE_COLUMNS, must, useCanBill, useIsOffice, useLoad, type InvoiceView } from "./data";
import { InvoiceBadges, Note } from "./parts";
import { paths } from "./paths";
import { dollars, invoiceTitle, matchesSearch, refusalWords, shownStatus, STATUS_BADGE, type ShownStatus } from "./rules";

const SCREEN = "Invoices";

/**
 * Invoices (SPEC "Screens": List page). Number, status badge, customer, job, issued, due, total,
 * balance; drafts first, then newest number first. Search by number or customer; filter by status
 * (Draft, Approved, Paid, Overdue, Void). Billing only (slice 5.1, useCanBill): anyone else is told
 * why (refusalWords; the database shows them nothing anyway). No main button: an invoice is made from
 * a done job ("Make invoice" on the Job page). "Money settings" opens the settings form (office only).
 */
export function InvoicesList() {
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");

  const load = useCallback(async (): Promise<InvoiceView[]> => {
    const rows = (must(await db().from("money_invoice_v1").select(INVOICE_COLUMNS)) ?? []) as InvoiceView[];
    return rows.sort((a, b) => (a.number ?? Infinity) === (b.number ?? Infinity) ? b.created_at.localeCompare(a.created_at) : (b.number ?? Infinity) - (a.number ?? Infinity));
  }, []);
  const { state, reload } = useLoad(load, "INVOICES-LIST", SCREEN, "We couldn't find your invoices.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    return state.data.filter((r) => (!status || shownStatus(r) === status) && matchesSearch(r, search));
  }, [state, search, status]);

  if (!canBill) {
    return <ListPage title={SCREEN} testId="screen-invoices" table={null} cards={null} empty={<Note>{refusalWords(isOffice)}</Note>} />;
  }

  const actions = isOffice ? (
    <Button data-testid="go-money-settings" onClick={() => void navigate(paths.settings)}>
      Money settings
    </Button>
  ) : null;

  if (state.status !== "ready") {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-invoices"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  const link = (r: InvoiceView) => (
    <Link to={paths.invoice(r.id)} className="text-text underline underline-offset-4">
      {invoiceTitle(r.number)}
    </Link>
  );
  const money = (r: InvoiceView, c: number) => dollars(c, r.currency);
  const balance = (r: InvoiceView) => (r.status === "approved" ? money(r, r.balance_cents) : "");
  const right = "text-right tabular-nums";
  const nothing =
    state.data.length === 0 ? (
      <Note testId="invoices-empty">No invoices yet. Open a done job and choose Make invoice.</Note>
    ) : rows.length === 0 ? (
      <Note>No invoices match. Try other words, or another status.</Note>
    ) : undefined;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-invoices"
      actions={actions}
      search={
        state.data.length > 0 ? (
          <SearchRow value={search} onChange={setSearch} label="Search by invoice number or customer">
            <SelectField
              id="invoice-status"
              label="Status"
              placeholder="All statuses"
              options={(Object.keys(STATUS_BADGE) as ShownStatus[]).map((s) => ({ value: s, label: STATUS_BADGE[s].label }))}
              value={status}
              onChange={(e) => setStatus(e.target.value)}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <ListTable head={["Invoice", "Status", "Customer", "Job", "Issued", "Due", "Total ($)", "Balance ($)"]}>
          {rows.map((r) => (
            <tr key={r.id} data-testid="invoice-row">
              <ListCell>{link(r)}</ListCell>
              <ListCell>
                <InvoiceBadges invoice={r} />
              </ListCell>
              <ListCell>{r.customer_name ?? ""}</ListCell>
              <ListCell>{r.job_number ? `Job ${r.job_number}` : ""}</ListCell>
              <ListCell>{dateWords(r.issued_on)}</ListCell>
              <ListCell>{dateWords(r.due_on)}</ListCell>
              <ListCell className={right}>{money(r, r.total_cents)}</ListCell>
              <ListCell className={right}>{balance(r)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((r) => (
            <ListCard
              key={r.id}
              testId="invoice-card"
              title={link(r)}
              badge={<InvoiceBadges invoice={r} />}
              facts={[r.customer_name ?? "", r.status === "approved" && !r.paid ? `${balance(r)} owing` : money(r, r.total_cents), r.due_on && r.status === "approved" ? `Due ${dateWords(r.due_on)}` : ""]
                .filter(Boolean)
                .join(" · ")}
            />
          ))}
        </ListCards>
      }
    />
  );
}
