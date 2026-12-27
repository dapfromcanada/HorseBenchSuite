import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { CUSTOMER_COLUMNS, db, must, useCanChange, useLoad, type CustomerRow } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";

const SCREEN = "Customers";
export const EMPTY_WORDS = "No customers yet. Add your first customer, or import your customer list.";

type Row = CustomerRow & { siteCount: number; openJobs: number; search: string };

/**
 * Customers (SPEC "Screens": List page). Name, contact, phone, number of sites, open jobs (status
 * open or scheduled, from customers_open_jobs_v1 over jobs' view). Search by name,
 * contact, phone, site or serial; "Show archived" filter. "Add customer" (the main button) and
 * "Import customers" for an Admin or office person; a tech sees the list read-only. This is also
 * the "Customers" setup step's screen (setup_steps.screen = /customers).
 */
export function CustomersList() {
  const canChange = useCanChange();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [showArchived, setShowArchived] = useState(false);

  const load = useCallback(async (): Promise<Row[]> => {
    const client = db();
    const [c, s, e, o] = await Promise.all([
      client.from("customers").select(CUSTOMER_COLUMNS).order("name"),
      client.from("customer_sites").select("id, customer_id, name, archived_at"),
      client.from("customer_equipment").select("site_id, serial"),
      client.from("customers_open_jobs_v1").select("customer_id, open_jobs"),
    ]);
    const open = new Map(((must(o) ?? []) as { customer_id: string; open_jobs: number }[]).map((x) => [x.customer_id, Number(x.open_jobs)]));
    const customers = (must(c) ?? []) as CustomerRow[];
    const sites = (must(s) ?? []) as { id: string; customer_id: string; name: string; archived_at: string | null }[];
    const machines = (must(e) ?? []) as { site_id: string; serial: string | null }[];
    return customers.map((cu) => {
      const own = sites.filter((x) => x.customer_id === cu.id);
      const serials = machines.filter((m) => own.some((x) => x.id === m.site_id)).map((m) => m.serial ?? "");
      return {
        ...cu,
        siteCount: own.filter((x) => !x.archived_at).length,
        openJobs: open.get(cu.id) ?? 0,
        search: [cu.name, cu.contact_name, cu.phone, ...own.map((x) => x.name), ...serials].join("\n").toLowerCase(),
      };
    });
  }, []);
  const { state, reload } = useLoad(load, "CUST-LIST", SCREEN, "We couldn't find your customers.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    const words = search.trim().toLowerCase();
    return state.data.filter((r) => (showArchived || !r.archived_at) && (!words || r.search.includes(words)));
  }, [state, search, showArchived]);

  const actions = canChange ? (
    <>
      <Button variant="neutral" onClick={() => void navigate(paths.importCustomers())}>
        Import customers
      </Button>
      <Button variant="main" onClick={() => void navigate(paths.addCustomer())}>
        Add customer
      </Button>
    </>
  ) : null;

  if (state.status !== "ready") {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-customers"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  const badge = (r: Row) => (r.archived_at ? <StatusBadge tone="neutral" label="Archived" /> : null);
  const nothing =
    state.data.length === 0 ? (
      <Note testId="customers-empty">{canChange ? EMPTY_WORDS : "No customers yet."}</Note>
    ) : rows.length === 0 ? (
      <Note>No customers match. Try other words, or tick "Show archived".</Note>
    ) : undefined;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-customers"
      actions={actions}
      // The search row goes in `search`, not `intro`: ListPage puts the intro in a <p>, and a search
      // box is a block (React: "<div> cannot be a descendant of <p>"; exploratory pass 2026-12-27 #14).
      search={
        state.data.length > 0 ? (
          <SearchRow
            value={search}
            onChange={setSearch}
            label="Search by name, contact, phone, site or serial"
          >
            <CheckboxField
              id="show-archived"
              label="Show archived"
              checked={showArchived}
              onChange={(e) => setShowArchived(e.target.checked)}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <ListTable head={["Name", "Status", "Contact", "Phone", "Sites", "Open jobs"]}>
          {rows.map((r) => (
            <tr key={r.id} data-testid="customer-row">
              <ListCell>
                <Link to={paths.customer(r.id)} className="text-text underline underline-offset-4 wrap-anywhere">
                  {r.name}
                </Link>
              </ListCell>
              <ListCell>{badge(r)}</ListCell>
              <ListCell>{r.contact_name}</ListCell>
              <ListCell>{r.phone}</ListCell>
              <ListCell className="text-right">{r.siteCount}</ListCell>
              <ListCell className="text-right">{r.openJobs}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((r) => (
            <ListCard
              key={r.id}
              testId="customer-card"
              title={
                <Link to={paths.customer(r.id)} className="text-text underline underline-offset-4 wrap-anywhere">
                  {r.name}
                </Link>
              }
              badge={badge(r)}
              facts={[r.contact_name, r.phone, `${r.openJobs} open job${r.openJobs === 1 ? "" : "s"}`].filter(Boolean).join(" · ")}
            />
          ))}
        </ListCards>
      }
    />
  );
}
