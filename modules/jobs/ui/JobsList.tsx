import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { dateWords, db, loadAssignments, loadNames, loadNeedsReview, loadQuotesRequired, must, useCanChange, useCanQuote, useLoad, type AssignmentView } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { LIST_WORDS, matchesSearch, pageOf, pageWords, STATUS_BADGE, statusBadge, type JobStatus } from "./rules";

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
  assigned: AssignmentView | null;
};

/**
 * needsReview: ids of jobs with field work still to review (the "Needs review" filter).
 * quotesRequired (slice 5.5): money's "Quotes required"; on, "New quote" takes the place of "Add job"
 * for people with Quotes (others who may add jobs keep "Add job", explore #15).
 */
type Data = { rows: Row[]; scheduleLoaded: boolean; needsReview: Set<string>; quotesRequired: boolean };

/** The filter's extra choice, after the statuses (SPEC Phase 2 "Screens (office)": filter "Needs review"). */
const NEEDS_REVIEW = "needs_review";

/**
 * Jobs (SPEC "Screens": List page). Number, status badge, customer, site, job type, due; newest
 * first. Search by number, customer or machine (name or serial); filter by status. "Add job" for
 * an Admin or office person; a tech sees the list read-only. With "Quotes required" on (slice 5.5),
 * "New quote" (money's form, for people with 'quotes') takes the place of "Add job": a new job
 * comes from an accepted quote. The database still allows a job without one.
 *
 * "Assigned": person and day from scheduling_assignment_v1. If that view can't be read the column
 * isn't shown at all: an empty column would read as "nobody assigned", a wrong answer.
 */
export function JobsList() {
  const canChange = useCanChange();
  const canQuote = useCanQuote();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");
  // E17: 50 rows a page (about 360 jobs in the fake shop); back to the first page on a new search or filter.
  const [page, setPage] = useState(0);

  const load = useCallback(async (): Promise<Data> => {
    const [jobs, names, assignments, needsReview, quotesRequired] = await Promise.all([
      db().from("jobs").select("id, number, status, due_on, customer_id, site_id, equipment_id, job_type_id").order("number", { ascending: false }),
      loadNames(),
      loadAssignments(),
      loadNeedsReview(),
      loadQuotesRequired(),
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
    const out = rows.map((j) => {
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
        assigned: assignments?.get(j.id) ?? null,
      };
    });
    return { rows: out, scheduleLoaded: assignments !== null, needsReview, quotesRequired };
  }, []);
  const { state, reload } = useLoad(load, "JOBS-LIST", SCREEN, "We couldn't find your jobs.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    const { needsReview } = state.data;
    const shown = (r: Row) => !status || (status === NEEDS_REVIEW ? needsReview.has(r.id) : r.status === status);
    return state.data.rows.filter((r) => shown(r) && matchesSearch(r, search));
  }, [state, search, status]);

  // "My jobs" (SPEC Phase 2 "Field screens"): the menu has one item per module, so the field
  // screen is reached from here. Everyone gets it: a tech's only way there, and an office person
  // can be assigned jobs too.
  const myJobs = (
    <Button data-testid="go-my-jobs" onClick={() => void navigate(paths.tablet)}>
      My jobs
    </Button>
  );
  const actions = (
    <>
      {myJobs}
      {/* Quotes required on: "New quote" for people with Quotes; everyone else who may add jobs
          keeps "Add job" (explore #15, Derek 2026-12-29), so work still comes in without a quote. */}
      {state.status === "ready" && state.data.quotesRequired && canQuote ? (
        <Button variant="main" data-testid="jobs-new-quote" onClick={() => void navigate(paths.newQuote)}>
          New quote
        </Button>
      ) : canChange ? (
        <Button variant="main" onClick={() => void navigate(paths.addJob)}>
          Add job
        </Button>
      ) : null}
    </>
  );

  if (state.status !== "ready") {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-jobs"
        actions={
          state.status === "failed" ? (
            <>
              {myJobs}
              <Button onClick={() => void reload()}>Try again</Button>
            </>
          ) : (
            actions
          )
        }
        table={null}
        cards={null}
        empty={
          state.status === "failed" ? (
            // Shell's request (E5): the server can't be reached, but work already on this tablet is
            // still in My jobs, which works from the tablet's own store.
            <div className="flex flex-col gap-3">
              <ErrorBox error={state.error} />
              <Note testId="jobs-offline-note">{LIST_WORDS.myJobsOnError}</Note>
            </div>
          ) : (
            <Note>Loading…</Note>
          )
        }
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
  const withSchedule = state.data.scheduleLoaded;
  const shown = pageOf(rows.length, page);
  const pageRows = rows.slice(shown.from, shown.to);
  const pager =
    shown.pages > 1 ? (
      <div data-testid="jobs-pager" className="flex flex-wrap items-center justify-between gap-3">
        <Note testId="jobs-page">{pageWords(shown, rows.length)}</Note>
        <div className="flex gap-3">
          <Button variant="neutral" disabled={shown.page === 0} onClick={() => setPage(shown.page - 1)}>
            Previous
          </Button>
          <Button variant="neutral" disabled={shown.page >= shown.pages - 1} onClick={() => setPage(shown.page + 1)}>
            Next
          </Button>
        </div>
      </div>
    ) : null;
  const assignedWords = (r: Row) => (r.assigned ? `${r.assigned.person_name}, ${dateWords(r.assigned.work_on)}` : "");
  const nothing =
    state.data.rows.length === 0 ? (
      <Note testId="jobs-empty">{canChange ? "No jobs yet. Add your first job." : "No jobs yet."}</Note>
    ) : rows.length === 0 ? (
      <Note>No jobs match. Try other words, or another status.</Note>
    ) : undefined;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-jobs"
      actions={actions}
      search={
        state.data.rows.length > 0 ? (
          <SearchRow
            value={search}
            onChange={(v) => {
              setSearch(v);
              setPage(0);
            }}
            label="Search by job number, customer or machine"
          >
            <SelectField
              id="job-status"
              label="Status"
              placeholder="All statuses"
              options={[
                ...(Object.keys(STATUS_BADGE) as JobStatus[]).map((s) => ({ value: s, label: STATUS_BADGE[s].label })),
                { value: NEEDS_REVIEW, label: "Needs review" },
              ]}
              value={status}
              onChange={(e) => {
                setStatus(e.target.value);
                setPage(0);
              }}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <>
          <ListTable head={["Job", "Status", "Customer", "Site", "Job type", "Due", ...(withSchedule ? ["Assigned"] : [])]}>
          {pageRows.map((r) => (
            <tr key={r.id} data-testid="job-row">
              <ListCell>{link(r)}</ListCell>
              <ListCell>{badge(r)}</ListCell>
              <ListCell>{r.customer}</ListCell>
              <ListCell>{r.site}</ListCell>
              <ListCell>{r.jobType}</ListCell>
              <ListCell>{dateWords(r.due_on)}</ListCell>
              {withSchedule ? <ListCell>{assignedWords(r)}</ListCell> : null}
            </tr>
          ))}
          </ListTable>
          {pager}
        </>
      }
      cards={
        <>
          <ListCards>
          {pageRows.map((r) => (
            <ListCard
              key={r.id}
              testId="job-card"
              title={link(r)}
              badge={badge(r)}
              facts={[r.customer, r.jobType, r.due_on ? `Due ${dateWords(r.due_on)}` : "", withSchedule ? assignedWords(r) : ""].filter(Boolean).join(" · ")}
            />
          ))}
          </ListCards>
          {pager}
        </>
      }
    />
  );
}
