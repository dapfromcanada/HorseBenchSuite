import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { dateWords, db, loadNames, must, useCanChange, useLoad } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { matchesSearch, STATUS_BADGE, statusBadge, type JobStatus } from "./rules";

const SCREEN = "Jobs";

type Row = {
  id: string;
  number: number;
  status: string;
  due_on: string | null;
  customer: string;
  site: string;
  machine: string;
  serial: string;
  jobType: string;
};

/**
 * Jobs (SPEC "Screens": List page). Number, status badge, customer, site, job type, due; newest
 * first. Search by number, customer or machine (name or serial); filter by status. "Add job" for
 * an Admin or office person; a tech sees the list read-only.
 *
 * Not shown yet: "assigned person and date". It comes from scheduling (slice h); an empty column
 * would read as "nobody assigned", a wrong answer.
 */
export function JobsList() {
  const canChange = useCanChange();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");

  const load = useCallback(async (): Promise<Row[]> => {
    const [jobs, names] = await Promise.all([
      db().from("jobs").select("id, number, status, due_on, customer_id, site_id, equipment_id, job_type_id").order("number", { ascending: false }),
      loadNames(),
    ]);
    const rows = (must(jobs) ?? []) as {
      id: string;
      number: number;
      status: string;
      due_on: string | null;
      customer_id: string;
      site_id: string;
      equipment_id: string | null;
      job_type_id: string;
    }[];
    const name = <T extends { id: string; name: string }>(list: T[], id: string | null) => list.find((x) => x.id === id)?.name ?? "";
    return rows.map((j) => {
      const machine = names.machines.find((m) => m.id === j.equipment_id);
      return {
        id: j.id,
        number: j.number,
        status: j.status,
        due_on: j.due_on,
        customer: name(names.customers, j.customer_id),
        site: name(names.sites, j.site_id),
        machine: machine?.name ?? "",
        serial: machine?.serial ?? "",
        jobType: name(names.types, j.job_type_id),
      };
    });
  }, []);
  const { state, reload } = useLoad(load, "JOBS-LIST", SCREEN, "We couldn't find your jobs.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    return state.data.filter((r) => (!status || r.status === status) && matchesSearch(r, search));
  }, [state, search, status]);

  const actions = canChange ? (
    <Button variant="main" onClick={() => void navigate(paths.addJob)}>
      Add job
    </Button>
  ) : null;

  if (state.status !== "ready") {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-jobs"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  const badge = (r: Row) => {
    const b = statusBadge(r.status);
    return <StatusBadge tone={b.tone} label={b.label} />;
  };
  const link = (r: Row) => (
    <Link to={paths.job(r.id)} className="text-text underline underline-offset-4">
      Job {r.number}
    </Link>
  );
  const nothing =
    state.data.length === 0 ? (
      <Note testId="jobs-empty">{canChange ? "No jobs yet. Add your first job." : "No jobs yet."}</Note>
    ) : rows.length === 0 ? (
      <Note>No jobs match. Try other words, or another status.</Note>
    ) : undefined;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-jobs"
      actions={actions}
      intro={
        state.data.length > 0 ? (
          <SearchRow value={search} onChange={setSearch} label="Search by job number, customer or machine">
            <SelectField
              id="job-status"
              label="Status"
              placeholder="All statuses"
              options={(Object.keys(STATUS_BADGE) as JobStatus[]).map((s) => ({ value: s, label: STATUS_BADGE[s].label }))}
              value={status}
              onChange={(e) => setStatus(e.target.value)}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <ListTable head={["Job", "Status", "Customer", "Site", "Job type", "Due"]}>
          {rows.map((r) => (
            <tr key={r.id} data-testid="job-row">
              <ListCell>{link(r)}</ListCell>
              <ListCell>{badge(r)}</ListCell>
              <ListCell>{r.customer}</ListCell>
              <ListCell>{r.site}</ListCell>
              <ListCell>{r.jobType}</ListCell>
              <ListCell>{dateWords(r.due_on)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((r) => (
            <ListCard
              key={r.id}
              testId="job-card"
              title={link(r)}
              badge={badge(r)}
              facts={[r.customer, r.jobType, r.due_on ? `Due ${dateWords(r.due_on)}` : ""].filter(Boolean).join(" · ")}
            />
          ))}
        </ListCards>
      }
    />
  );
}
