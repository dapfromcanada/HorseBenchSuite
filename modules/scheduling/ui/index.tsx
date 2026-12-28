import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { ScheduleForm } from "./ScheduleForm";
import { ScheduleList } from "./ScheduleList";

/**
 * scheduling's screens, for the app shell (apps/web) to import as "@modules/scheduling/ui".
 *
 *   SchedulingRoutes  every scheduling screen, under /m/scheduling (the shell wires
 *                     <Route path="/m/scheduling/*" element={<SchedulingRoutes />} />, signed in,
 *                     module on). Each screen checks the role itself; the database is the real lock.
 *
 * Phase 2: jobs' Job page renders RecallDialog (below) behind its "Recall" button when the job is
 * out on a tablet. The Schedule list and form read scheduling_assignment_v2 ("Out" badge).
 *
 * jobs' Job page shows the assigned person and day (from scheduling_assignment_v1) and its own
 * Schedule / Move (links to /m/scheduling/job/:jobId), Take off schedule (scheduling_unassign) and
 * Cancel job (scheduling_cancel_job) buttons: agreed with jobs by mail, 2026-12-06.
 *
 *   /m/scheduling              Schedule (List page; admin, office; read-only with Assign people off) or
 *                              My schedule (a tech's own, read-only)
 *   /m/scheduling/job/:jobId   Schedule a job (Form; admin, office): schedule or move
 *   anything else under it     the shell's NotFound ("We couldn't find that page.")
 */
export function SchedulingRoutes() {
  return (
    <Routes>
      <Route index element={<ScheduleList />} />
      <Route path="job/:jobId" element={<ScheduleForm />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { SCHEDULING_BASE, schedulingPaths } from "./paths";
export { ScheduleList } from "./ScheduleList";
export { ScheduleForm } from "./ScheduleForm";
/** Recall (Phase 2): jobs' Job page renders it for a job out on a tablet (agreed by mail 2026-12-07). */
export { RecallDialog } from "./RecallDialog";
