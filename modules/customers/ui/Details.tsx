import { useCallback, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import {
  CUSTOMER_COLUMNS,
  db,
  EQUIPMENT_COLUMNS,
  JOB_COLUMNS,
  must,
  SITE_COLUMNS,
  useCanChange,
  useLoad,
  type CustomerRow,
  type EquipmentRow,
  type JobRow,
  type Loaded,
  type SiteRow,
} from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { addressLine, jobBadge, jobPath, jobWhen } from "./rules";
import { useRowActions } from "./rowActions";

/**
 * The three detail pages (SPEC "Screens": Customer; Site / equipment). Title with an Archived
 * badge, key facts in the side panel, tabs. Jobs tabs list the jobs from jobs' view jobs_job_v1,
 * newest (highest number) first, each linking to jobs' Job page. Buttons only for an Admin or
 * office person; a tech reads.
 */

const archivedBadge = (archivedAt: string | null) =>
  archivedAt ? <StatusBadge tone="neutral" label="Archived" testId="archived-badge" /> : null;

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

function LinkTo({ to, children }: { to: string; children: ReactNode }) {
  return (
    <Link to={to} className="text-text underline underline-offset-4 wrap-anywhere">
      {children}
    </Link>
  );
}

/** Loading and failed states, the same on every detail page. */
function NotReady({ title, testId, state, reload }: { title: string; testId: string; state: Loaded<unknown>; reload: () => void }) {
  if (state.status === "failed") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={reload}>Try again</Button>}>
        <ErrorBox error={state.error} />
      </FormPage>
    );
  }
  // Not the screen's own test id: a test waiting for the page must not stop at "Loading…".
  return (
    <FormPage title={title} testId="screen-loading">
      <FormMessage>Loading…</FormMessage>
    </FormPage>
  );
}

function Notes({ text }: { text: string | null }) {
  return <Note>{text && text.trim() ? text : "No notes."}</Note>;
}

function MachineList({ machines }: { machines: EquipmentRow[] }) {
  if (!machines.length) return <Note>No equipment at this site yet.</Note>;
  return (
    <ul className="m-0 flex list-none flex-col gap-2 p-0">
      {machines.map((m) => (
        <li key={m.id} data-testid="equipment-item" className="flex flex-wrap items-center gap-3 text-body text-text">
          <LinkTo to={paths.equipment(m.id)}>{m.name}</LinkTo>
          <span className="text-text-muted">{[m.make, m.model, m.serial].filter(Boolean).join(" · ")}</span>
          {archivedBadge(m.archived_at)}
        </li>
      ))}
    </ul>
  );
}

/** jobs_job_v1 rows for one customer, site or machine, newest first. */
async function loadJobs(column: "customer_id" | "site_id" | "equipment_id", id: string): Promise<JobRow[]> {
  return (must(await db().from("jobs_job_v1").select(JOB_COLUMNS).eq(column, id).order("number", { ascending: false })) ?? []) as JobRow[];
}

/**
 * A Jobs tab (SPEC "Screens": job history, newest first): number (a link to the Job page), status
 * badge, job type, where (on the customer and site pages) and the done or due date.
 */
function JobList({ jobs, where }: { jobs: JobRow[]; where?: (j: JobRow) => string }) {
  if (!jobs.length) return <Note testId="jobs-none">No jobs yet.</Note>;
  return (
    <ul data-testid="job-list" className="m-0 flex list-none flex-col gap-2 p-0">
      {jobs.map((j) => {
        const b = jobBadge(j.status);
        return (
          <li key={j.id} data-testid="job-item" className="flex flex-wrap items-center gap-3 text-body text-text">
            <LinkTo to={jobPath(j.id)}>{`Job ${j.number}`}</LinkTo>
            <StatusBadge tone={b.tone} label={b.label} />
            <span>{j.job_type_name}</span>
            <span className="text-text-muted">{[where?.(j), jobWhen(j)].filter(Boolean).join(" · ")}</span>
          </li>
        );
      })}
    </ul>
  );
}

// ---------------------------------------------------------------------------------------- customer

type CustomerData = { customer: CustomerRow; sites: SiteRow[]; machines: EquipmentRow[]; jobs: JobRow[] };

export function CustomerDetail() {
  const { customerId = "" } = useParams();
  const load = useCallback(async (): Promise<CustomerData | null> => {
    const client = db();
    const customer = must(await client.from("customers").select(CUSTOMER_COLUMNS).eq("id", customerId).maybeSingle()) as CustomerRow | null;
    if (!customer) return null;
    const sites = (must(await client.from("customer_sites").select(SITE_COLUMNS).eq("customer_id", customerId).order("name")) ?? []) as SiteRow[];
    const machines = sites.length
      ? ((must(await client.from("customer_equipment").select(EQUIPMENT_COLUMNS).in("site_id", sites.map((s) => s.id)).order("name")) ?? []) as EquipmentRow[])
      : [];
    const jobs = await loadJobs("customer_id", customerId);
    return { customer, sites, machines, jobs };
  }, [customerId]);
  const { state, reload } = useLoad(load, "CUST-CUSTOMER", "Customer", "We couldn't find that customer.");
  if (state.status !== "ready") return <NotReady title="Customer" testId="screen-customer" state={state} reload={() => void reload()} />;
  return <CustomerView data={state.data} reload={() => void reload()} />;
}

function CustomerView({ data, reload }: { data: CustomerData; reload: () => void }) {
  const { customer, sites, machines, jobs } = data;
  const canChange = useCanChange();
  const navigate = useNavigate();
  const row = useRowActions({
    kind: "customer",
    id: customer.id,
    name: customer.name,
    archived: !!customer.archived_at,
    screen: "Customer",
    deleteNote: `Its ${sites.length} site${sites.length === 1 ? "" : "s"} and ${machines.length} machine${machines.length === 1 ? "" : "s"} are deleted too.`,
    onChanged: reload,
    onDeleted: () => void navigate(paths.customers()),
  });
  return (
    <>
      <DetailPage
        title={customer.name}
        badge={archivedBadge(customer.archived_at)}
        testId="screen-customer"
        actions={
          canChange ? (
            <>
              {row.buttons}
              <Button variant="neutral" onClick={() => void navigate(paths.editCustomer(customer.id))}>
                Edit customer
              </Button>
              <Button variant="main" onClick={() => void navigate(paths.addSite(customer.id))}>
                Add site
              </Button>
            </>
          ) : null
        }
        facts={[
          { label: "Contact", value: dash(customer.contact_name) },
          { label: "Phone", value: dash(customer.phone) },
          { label: "Email", value: dash(customer.email) },
        ]}
        tabs={[
          {
            id: "sites",
            label: "Sites",
            content: (
              <div className="flex flex-col gap-4">
                {row.error}
                {sites.map((s) => (
                  <div key={s.id} data-testid="site-item" className="flex flex-col gap-2 rounded-card border border-border bg-surface p-4">
                    <div className="flex flex-wrap items-center gap-3">
                      <span className="text-emphasis font-semibold">
                        <LinkTo to={paths.site(s.id)}>{s.name}</LinkTo>
                      </span>
                      {archivedBadge(s.archived_at)}
                    </div>
                    <Note>{addressLine(s) || "No address yet."}</Note>
                    <MachineList machines={machines.filter((m) => m.site_id === s.id)} />
                  </div>
                ))}
              </div>
            ),
          },
          {
            id: "jobs",
            label: "Jobs",
            content: (
              <JobList
                jobs={jobs}
                where={(j) =>
                  [sites.find((s) => s.id === j.site_id)?.name, machines.find((m) => m.id === j.equipment_id)?.name].filter(Boolean).join(", ")
                }
              />
            ),
          },
          { id: "notes", label: "Notes", content: <Notes text={customer.notes} /> },
        ]}
      />
      {row.dialog}
    </>
  );
}

// ---------------------------------------------------------------------------------------- site

type SiteData = { site: SiteRow; customer: CustomerRow; machines: EquipmentRow[]; jobs: JobRow[] };

export function SiteDetail() {
  const { siteId = "" } = useParams();
  const load = useCallback(async (): Promise<SiteData | null> => {
    const client = db();
    const site = must(await client.from("customer_sites").select(SITE_COLUMNS).eq("id", siteId).maybeSingle()) as SiteRow | null;
    if (!site) return null;
    const customer = must(await client.from("customers").select(CUSTOMER_COLUMNS).eq("id", site.customer_id).maybeSingle()) as CustomerRow | null;
    if (!customer) return null;
    const machines = (must(await client.from("customer_equipment").select(EQUIPMENT_COLUMNS).eq("site_id", siteId).order("name")) ?? []) as EquipmentRow[];
    const jobs = await loadJobs("site_id", siteId);
    return { site, customer, machines, jobs };
  }, [siteId]);
  const { state, reload } = useLoad(load, "CUST-SITE", "Site", "We couldn't find that site.");
  if (state.status !== "ready") return <NotReady title="Site" testId="screen-site" state={state} reload={() => void reload()} />;
  return <SiteView data={state.data} reload={() => void reload()} />;
}

function SiteView({ data, reload }: { data: SiteData; reload: () => void }) {
  const { site, customer, machines, jobs } = data;
  const canChange = useCanChange();
  const navigate = useNavigate();
  const row = useRowActions({
    kind: "site",
    id: site.id,
    name: site.name,
    archived: !!site.archived_at,
    screen: "Site",
    deleteNote: machines.length ? `Its ${machines.length} machine${machines.length === 1 ? " is" : "s are"} deleted too.` : undefined,
    onChanged: reload,
    onDeleted: () => void navigate(paths.customer(customer.id)),
  });
  return (
    <>
      <DetailPage
        title={site.name}
        badge={archivedBadge(site.archived_at)}
        testId="screen-site"
        actions={
          canChange ? (
            <>
              {row.buttons}
              <Button variant="neutral" onClick={() => void navigate(paths.editSite(site.id))}>
                Edit site
              </Button>
              <Button variant="main" onClick={() => void navigate(paths.addEquipment(site.id))}>
                Add equipment
              </Button>
            </>
          ) : null
        }
        facts={[
          { label: "Customer", value: <LinkTo to={paths.customer(customer.id)}>{customer.name}</LinkTo> },
          { label: "Address", value: addressLine(site) || "—" },
        ]}
        tabs={[
          {
            id: "equipment",
            label: "Equipment",
            content: (
              <div className="flex flex-col gap-4">
                {row.error}
                <MachineList machines={machines} />
              </div>
            ),
          },
          {
            id: "jobs",
            label: "Jobs",
            content: <JobList jobs={jobs} where={(j) => machines.find((m) => m.id === j.equipment_id)?.name ?? ""} />,
          },
          { id: "notes", label: "Notes", content: <Notes text={site.notes} /> },
        ]}
      />
      {row.dialog}
    </>
  );
}

// ---------------------------------------------------------------------------------------- equipment

type EquipmentData = { machine: EquipmentRow; site: SiteRow; customer: CustomerRow; jobs: JobRow[] };

export function EquipmentDetail() {
  const { equipmentId = "" } = useParams();
  const load = useCallback(async (): Promise<EquipmentData | null> => {
    const client = db();
    const machine = must(await client.from("customer_equipment").select(EQUIPMENT_COLUMNS).eq("id", equipmentId).maybeSingle()) as EquipmentRow | null;
    if (!machine) return null;
    const site = must(await client.from("customer_sites").select(SITE_COLUMNS).eq("id", machine.site_id).maybeSingle()) as SiteRow | null;
    if (!site) return null;
    const customer = must(await client.from("customers").select(CUSTOMER_COLUMNS).eq("id", site.customer_id).maybeSingle()) as CustomerRow | null;
    if (!customer) return null;
    const jobs = await loadJobs("equipment_id", equipmentId);
    return { machine, site, customer, jobs };
  }, [equipmentId]);
  const { state, reload } = useLoad(load, "CUST-EQUIPMENT", "Equipment", "We couldn't find that equipment.");
  if (state.status !== "ready") return <NotReady title="Equipment" testId="screen-equipment" state={state} reload={() => void reload()} />;
  return <EquipmentView data={state.data} reload={() => void reload()} />;
}

function EquipmentView({ data, reload }: { data: EquipmentData; reload: () => void }) {
  const { machine, site, customer, jobs } = data;
  const canChange = useCanChange();
  const navigate = useNavigate();
  const row = useRowActions({
    kind: "equipment",
    id: machine.id,
    name: machine.name,
    archived: !!machine.archived_at,
    screen: "Equipment",
    onChanged: reload,
    onDeleted: () => void navigate(paths.site(site.id)),
  });
  return (
    <>
      <DetailPage
        title={machine.name}
        badge={archivedBadge(machine.archived_at)}
        testId="screen-equipment"
        actions={
          canChange ? (
            <>
              {row.buttons}
              <Button variant="main" onClick={() => void navigate(paths.editEquipment(machine.id))}>
                Edit equipment
              </Button>
            </>
          ) : null
        }
        facts={[
          { label: "Customer", value: <LinkTo to={paths.customer(customer.id)}>{customer.name}</LinkTo> },
          { label: "Site", value: <LinkTo to={paths.site(site.id)}>{site.name}</LinkTo> },
          { label: "Make", value: dash(machine.make) },
          { label: "Model", value: dash(machine.model) },
          { label: "Serial", value: dash(machine.serial) },
        ]}
        tabs={[
          {
            id: "jobs",
            label: "Jobs",
            content: (
              <div className="flex flex-col gap-4">
                {row.error}
                <JobList jobs={jobs} />
              </div>
            ),
          },
          { id: "notes", label: "Notes", content: <Notes text={machine.notes} /> },
        ]}
      />
      {row.dialog}
    </>
  );
}
