import { useCallback, useEffect, useMemo, useRef, useState } from "react";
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
import {
  ASSIGNMENT_COLUMNS,
  ASSIGNMENT_VIEW,
  db,
  loadActivePeople,
  loadPlaceNames,
  must,
  shopToday,
  useLoad,
  useMe,
  WORK_ORDER_COLUMNS,
  WORK_ORDER_VIEW,
  workOrdersOn,
  type AssignmentRow,
  type WorkOrderScheduleRow,
} from "./data";
import { schedulingPaths } from "./paths";
import { addDays, allWarnings, dayHeading, emptyWeekWords, filterRows, groupByDay, onlyNew, problemSentence, STATUS_BADGE, timeWords, workOrderWho } from "./rules";

/**
 * One line on the schedule: a job's assignment (work orders off) or a work order (on, slice 5.2).
 * people: everyone on it (the assigned person; or the supervisor and the crew).
 */
type Row = AssignmentRow & {
  key: string;
  customer: string;
  site: string;
  people: string[];
  workOrder: { number: number; title: string; crew: string[] } | null;
};
type Data = { today: string; rows: Row[]; workOrders: boolean; people: [string, string][] };

/**
 * Schedule (SPEC "Screens": List page). Rows by day, today first; each row: day, time, person, job
 * number, customer, site, job type, status badge ("Out" for a job out on a tablet, Phase 2), and a
 * red "Problem" badge on any assignment whose person isn't certified for that day any more (live,
 * from scheduling_assignment_v2). Filters:
 * person (every active person in the business), the week (7 days from a day; from today by
 * default; only that week is loaded, again on each change), problems only. On touch: one card per
 * assignment. A tech sees only their own rows, read-only, as "My schedule". An office person with
 * "Assign people" off sees the whole shop's, read-only (Derek 2026-12-28, explore #3).
 *
 * Under the search row, only for someone who can change the schedule: ai's "Suggest techs" panel (ai's piece,
 * modules/ai/ui/SuggestTechs.tsx; it hides itself for techs and when AI is off). After an approval
 * the list loads again quietly (refresh, no "Loading…"), so the panel and its other suggestions stay.
 */
export function ScheduleList() {
  const me = useMe();
  const { layout } = useFrame();
  const mine = !me.seesAll;
  const title = mine ? "My schedule" : "Schedule";

  const [from, setFrom] = useState("");
  // The week asked for, read by load() without making it a new function (a new load would show
  // "Loading…" and drop the filters while someone picks a day).
  const fromRef = useRef(from);

  // Only the week on show is loaded, never every work order the shop ever had (5.9: all 342 seeded
  // ones took 4-5 s, and a real shop has thousands). "Week from" loads again, quietly.
  const load = useCallback(async (): Promise<Data> => {
    const [today, on, places, people] = await Promise.all([shopToday(), workOrdersOn(), loadPlaceNames(), loadActivePeople(mine)]);
    const start = fromRef.current || today;
    const end = addDays(start, 6);
    if (on) {
      // Work orders on: one line per work order with a day and someone on it, or outside or client
      // work with a day (slice 5.4: the vendor or "Client" in place of a crew); warnings, never a refusal.
      const w = await db()
        .from(WORK_ORDER_VIEW)
        .select(WORK_ORDER_COLUMNS)
        .in("status", ["open", "scheduled", "done"])
        .gte("work_on", start)
        .lte("work_on", end);
      const rows = ((must(w) ?? []) as WorkOrderScheduleRow[])
        .filter((r) => r.kind !== "ours" || r.supervisor_id !== null || r.crew_ids.length > 0)
        .map(
          (r): Row => ({
            key: r.work_order_id,
            job_id: r.job_id,
            user_id: r.supervisor_id ?? "",
            person_name: workOrderWho(r.kind, r.supervisor_name, r.vendor_name),
            work_on: r.work_on ?? "",
            start_time: r.start_time,
            expected_minutes: null,
            problems: allWarnings(r.warnings, [...r.overlap_warnings, ...r.planning_warnings]),
            job_number: r.job_number,
            // The badge is this work order's own: Out while it's on a tablet (slice 5.3), else its status.
            job_status: r.checked_out ? "checked_out" : r.status,
            job_type_id: "",
            job_type_name: r.job_type_name,
            usual_labour_minutes: null,
            customer_id: r.customer_id,
            site_id: r.site_id,
            checked_out: r.checked_out,
            checked_out_by: null,
            checked_out_by_name: null,
            customer: places.customers.get(r.customer_id) ?? "",
            site: places.sites.get(r.site_id) ?? "",
            people: [...(r.supervisor_id ? [r.supervisor_id] : []), ...r.crew_ids],
            workOrder: { number: r.number, title: r.title, crew: r.crew_names.filter(Boolean) },
          }),
        );
      return { today, rows, workOrders: true, people };
    }
    const a = await db()
      .from(ASSIGNMENT_VIEW)
      .select(ASSIGNMENT_COLUMNS)
      .in("job_status", ["open", "scheduled", "checked_out", "done"])
      .gte("work_on", start)
      .lte("work_on", end);
    const rows = ((must(a) ?? []) as AssignmentRow[]).map((r) => ({
      ...r,
      key: r.job_id,
      customer: places.customers.get(r.customer_id) ?? "",
      site: places.sites.get(r.site_id) ?? "",
      people: [r.user_id],
      workOrder: null,
    }));
    return { today, rows, workOrders: false, people };
  }, [mine]);
  const { state, reload, refresh } = useLoad(load, "SCHEDULE-LIST", title, "We couldn't find the schedule.");
  // A new week: load it quietly (the first load is useLoad's own; "" is the week it shows).
  const [isNewWeek] = useState(() => onlyNew(""));
  useEffect(() => {
    if (!isNewWeek(from)) return;
    fromRef.current = from;
    void refresh();
  }, [from, refresh, isNewWeek]);

  const [search, setSearch] = useState("");
  const [person, setPerson] = useState("");
  const [problemsOnly, setProblemsOnly] = useState(false);

  const view = useMemo(() => {
    if (state.status !== "ready") return null;
    const start = from || state.data.today;
    const words = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const who = mine ? (me.userId ?? "-") : person;
    const rows = filterRows(state.data.rows, {
      userId: "",
      from: start,
      to: addDays(start, 6),
      problemsOnly,
    }).filter((r) => {
      if (who && !r.people.includes(who)) return false;
      const text = [String(r.job_number), r.customer, r.site, r.person_name ?? ""].join("\n").toLowerCase();
      return words.every((w) => text.includes(w));
    });
    return { start, groups: groupByDay(rows), count: rows.length, people: state.data.people };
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

  const workOrders = state.data.workOrders;
  const badges = (r: Row) => {
    const s = STATUS_BADGE[r.job_status] ?? { tone: "danger" as const, label: r.job_status };
    return (
      <span className="flex flex-wrap gap-2">
        <StatusBadge tone={s.tone} label={s.label} testId={r.job_status === "checked_out" ? "schedule-out" : undefined} />
        {r.problems.length ? (
          workOrders ? (
            <StatusBadge tone="todo" label="Warning" testId="schedule-warning" />
          ) : (
            <StatusBadge tone="danger" label="Problem" testId="schedule-problem" />
          )
        ) : null}
      </span>
    );
  };
  const link = (r: Row) => (
    <>
      <Link to={schedulingPaths.job(r.job_id)} className="text-text underline underline-offset-4">
        Job {r.job_number}
      </Link>
      {r.workOrder ? (
        <span data-testid="schedule-work-order" className="block text-note text-text-muted">
          Work order {r.workOrder.number}: {r.workOrder.title}
        </span>
      ) : null}
    </>
  );
  const problemNote = (r: Row) =>
    r.problems.length ? (
      workOrders ? (
        // Already full sentences, each starting "Warning: ".
        <span data-testid="schedule-warning-text" className="block text-note text-warning-text">
          {r.problems.join(" ")}
        </span>
      ) : (
        <span className="block text-note text-danger-text">{r.problems.map(problemSentence).join(" ")}</span>
      )
    ) : null;
  const crewNote = (r: Row) =>
    r.workOrder && r.workOrder.crew.length ? (
      <span className="block text-note text-text-muted">Crew: {r.workOrder.crew.join(", ")}</span>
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
      <CheckboxField
        id="schedule-problems"
        label={workOrders ? "Warnings only" : "Problems only"}
        checked={problemsOnly}
        onChange={(e) => setProblemsOnly(e.target.checked)}
      />
    </>
  );

  const empty =
    view.count === 0 ? (
      <p data-testid="schedule-empty" className="m-0 text-body text-text-muted">
        {problemsOnly
          ? workOrders
            ? "No warnings in this week."
            : "No problems in this week."
          : emptyWeekWords(me.seesAll, me.canChange)}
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
          {!me.canChange ? null : <SuggestTechs onChanged={() => void refresh()} />}
        </>
      }
      empty={empty}
      table={
        <ListTable head={["Day", "Time", "Person", "Job", "Customer", "Site", "Job type", "Status"]}>
          {view.groups.flatMap((g) =>
            g.rows.map((r) => (
              <tr key={r.key} data-testid="schedule-row">
                <ListCell>{dayHeading(g.day)}</ListCell>
                <ListCell>{timeWords(r.start_time)}</ListCell>
                <ListCell>
                  {r.person_name}
                  {crewNote(r)}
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
                key={r.key}
                testId="schedule-card"
                title={link(r)}
                badge={badges(r)}
                facts={
                  <>
                    {[dayHeading(g.day), timeWords(r.start_time), mine ? "" : (r.person_name ?? ""), r.customer, r.job_type_name]
                      .filter(Boolean)
                      .join(" · ")}
                    {crewNote(r)}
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
