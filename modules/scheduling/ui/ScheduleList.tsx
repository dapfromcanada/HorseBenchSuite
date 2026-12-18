import { useCallback, useMemo, useState } from "react";
import { Link } from "react-router";
import { useFrame } from "@/components/app/AppFrame";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { SuggestTechs } from "@modules/ai/ui/SuggestTechs";
import { ASSIGNMENT_COLUMNS, ASSIGNMENT_VIEW, db, loadPlaceNames, must, shopToday, useLoad, useMe, type AssignmentRow } from "./data";
import { schedulingPaths } from "./paths";
import { addDays, dayHeading, filterRows, groupByDay, problemSentence, STATUS_BADGE, timeWords } from "./rules";

type Row = AssignmentRow & { customer: string; site: string };
type Data = { today: string; rows: Row[] };

/**
 * Schedule (SPEC "Screens": List page). Rows by day, today first; each row: day, time, person, job
 * number, customer, site, job type, status badge ("Out" for a job out on a tablet, Phase 2), and a
 * red "Problem" badge on any assignment whose person isn't certified for that day any more (live,
 * from scheduling_assignment_v2). Filters:
 * person, the week (7 days from a day; from today by default), problems only. On touch: one card per
 * assignment. A tech sees only their own rows, read-only, as "My schedule".
 *
 * Under the search row, on the office's Schedule only: ai's "Suggest techs" panel (ai's piece,
 * modules/ai/ui/SuggestTechs.tsx; it hides itself for techs and when AI is off). After an approval
 * the list loads again quietly (refresh, no "Loading…"), so the panel and its other suggestions stay.
 */
export function ScheduleList() {
  const me = useMe();
  const { layout } = useFrame();
  const mine = !me.canChange;
  const title = mine ? "My schedule" : "Schedule";

  const load = useCallback(async (): Promise<Data> => {
    const [today, a, places] = await Promise.all([
      shopToday(),
      db().from(ASSIGNMENT_VIEW).select(ASSIGNMENT_COLUMNS).in("job_status", ["open", "scheduled", "checked_out", "done"]),
      loadPlaceNames(),
    ]);
    const rows = ((must(a) ?? []) as AssignmentRow[]).map((r) => ({
      ...r,
      customer: places.customers.get(r.customer_id) ?? "",
      site: places.sites.get(r.site_id) ?? "",
    }));
    return { today, rows };
  }, []);
  const { state, reload, refresh } = useLoad(load, "SCHEDULE-LIST", title, "We couldn't find the schedule.");

  const [search, setSearch] = useState("");
  const [person, setPerson] = useState("");
  const [from, setFrom] = useState("");
  const [problemsOnly, setProblemsOnly] = useState(false);

  const view = useMemo(() => {
    if (state.status !== "ready") return null;
    const start = from || state.data.today;
    const words = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const rows = filterRows(state.data.rows, {
      userId: mine ? (me.userId ?? "-") : person,
      from: start,
      to: addDays(start, 6),
      problemsOnly,
    }).filter((r) => {
      const text = [String(r.job_number), r.customer, r.site, r.person_name ?? ""].join("\n").toLowerCase();
      return words.every((w) => text.includes(w));
    });
    const people = new Map<string, string>();
    for (const r of state.data.rows) people.set(r.user_id, r.person_name ?? "");
    return { start, groups: groupByDay(rows), count: rows.length, people: [...people].sort((a, b) => a[1].localeCompare(b[1])) };
  }, [state, from, search, person, problemsOnly, mine, me.userId]);

  if (state.status !== "ready" || !view) {
    return (
      <ListPage
        title={title}
        testId="screen-schedule"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : null}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <p className="m-0 text-body text-text-muted">Loading…</p>}
      />
    );
  }

  const badges = (r: Row) => {
    const s = STATUS_BADGE[r.job_status] ?? { tone: "danger" as const, label: r.job_status };
    return (
      <span className="flex flex-wrap gap-2">
        <StatusBadge tone={s.tone} label={s.label} testId={r.job_status === "checked_out" ? "schedule-out" : undefined} />
        {r.problems.length ? <StatusBadge tone="danger" label="Problem" testId="schedule-problem" /> : null}
      </span>
    );
  };
  const link = (r: Row) => (
    <Link to={schedulingPaths.job(r.job_id)} className="text-text underline underline-offset-4">
      Job {r.job_number}
    </Link>
  );
  const problemNote = (r: Row) =>
    r.problems.length ? (
      <span className="block text-note text-danger-text">{r.problems.map(problemSentence).join(" ")}</span>
    ) : null;

  const searchLabel = "Search by job number, customer, site or person";
  const filters = (
    <>
      {mine ? null : (
        <SelectField
          id="schedule-person"
          label="Person"
          placeholder="Everyone"
          options={view.people.map(([id, name]) => ({ value: id, label: name }))}
          value={person}
          onChange={(e) => setPerson(e.target.value)}
        />
      )}
      <Field id="schedule-from" label="Week from" type="date" value={view.start} onChange={(e) => setFrom(e.target.value)} />
      <CheckboxField id="schedule-problems" label="Problems only" checked={problemsOnly} onChange={(e) => setProblemsOnly(e.target.checked)} />
    </>
  );

  const empty =
    view.count === 0 ? (
      <p data-testid="schedule-empty" className="m-0 text-body text-text-muted">
        {problemsOnly
          ? "No problems in this week."
          : mine
            ? "Nothing on your schedule this week."
            : "Nothing scheduled this week. Open a job and choose Schedule."}
      </p>
    ) : undefined;

  return (
    <ListPage
      title={title}
      testId="screen-schedule"
      search={
        <>
          {layout === "touch" ? (
            // On touch the search box gets its own full-width row; the filters wrap below it.
            <div className="flex flex-col gap-4">
              <SearchRow value={search} onChange={setSearch} label={searchLabel} />
              <div data-testid="schedule-filters" className="flex flex-wrap items-end gap-4">
                {filters}
              </div>
            </div>
          ) : (
            <SearchRow value={search} onChange={setSearch} label={searchLabel}>
              {filters}
            </SearchRow>
          )}
          {mine ? null : <SuggestTechs onChanged={() => void refresh()} />}
        </>
      }
      empty={empty}
      table={
        <ListTable head={["Day", "Time", "Person", "Job", "Customer", "Site", "Job type", "Status"]}>
          {view.groups.flatMap((g) =>
            g.rows.map((r) => (
              <tr key={r.job_id} data-testid="schedule-row">
                <ListCell>{dayHeading(g.day)}</ListCell>
                <ListCell>{timeWords(r.start_time)}</ListCell>
                <ListCell>
                  {r.person_name}
                  {problemNote(r)}
                </ListCell>
                <ListCell>{link(r)}</ListCell>
                <ListCell>{r.customer}</ListCell>
                <ListCell>{r.site}</ListCell>
                <ListCell>{r.job_type_name}</ListCell>
                <ListCell>{badges(r)}</ListCell>
              </tr>
            )),
          )}
        </ListTable>
      }
      cards={
        <ListCards>
          {view.groups.flatMap((g) =>
            g.rows.map((r) => (
              <ListCard
                key={r.job_id}
                testId="schedule-card"
                title={link(r)}
                badge={badges(r)}
                facts={
                  <>
                    {[dayHeading(g.day), timeWords(r.start_time), mine ? "" : (r.person_name ?? ""), r.customer, r.job_type_name]
                      .filter(Boolean)
                      .join(" · ")}
                    {problemNote(r)}
                  </>
                }
              />
            )),
          )}
        </ListCards>
      }
    />
  );
}
