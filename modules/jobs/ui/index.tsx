import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { JobForm } from "./JobForm";
import { JobPage } from "./JobPage";
import { JobsList } from "./JobsList";
import { MarkDone } from "./MarkDone";
import { JobTypeForm, JobTypes } from "./JobTypes";
import { PermitForm } from "./Permits";
import { MyJobs, TabletJob } from "./Tablet";
import { WorkOrderForm, WorkOrderPage } from "./WorkOrders";

/**
 * jobs' screens, for the app shell (apps/web) to import as "@modules/jobs/ui".
 *
 *   JobsRoutes       every jobs screen, under /m/jobs (the shell wires
 *                    <Route path="/m/jobs/*" element={<JobsRoutes />} />, signed in, module on).
 *                    Every screen checks the role itself (a tech sees read-only pages and the forms
 *                    say who may change); the database is the real lock.
 *   JOBS_BASE        "/m/jobs"
 *   JOB_TYPES_ROUTE  "/m/jobs/types", the setup step's screen
 *
 *   /m/jobs                      Jobs (List page)
 *   /m/jobs/new                  Add job (Form; admin, office)
 *   /m/jobs/job/:jobId           Job (Detail page)
 *   /m/jobs/job/:jobId/edit      Edit job (Form; admin, office; open or scheduled jobs)
 *   /m/jobs/job/:jobId/done      Mark done (Form; admin, office, or the person assigned; scheduled jobs)
 *   /m/jobs/job/:jobId/work-orders/new          Add work order (Form; 'jobs'; slice 5.2, setting on)
 *   /m/jobs/job/:jobId/work-orders/:number      Work order (Detail page; setting on)
 *   /m/jobs/job/:jobId/work-orders/:number/edit Edit work order (Form; 'jobs')
 *   /m/jobs/job/:jobId/permits/new              Add permit (Form; 'jobs'; slice 5.4, setting on)
 *   /m/jobs/job/:jobId/permits/:permitId        Edit permit (Form; 'jobs')
 *   Schedule and Move go to scheduling's form, /m/scheduling/job/:jobId (scheduling's screen).
 *   /m/jobs/types                Job types (List page) + the first job number; the setup step's screen
 *   /m/jobs/types/new            Add job type (Form; admin, office)
 *   /m/jobs/types/:typeId        Edit job type (Form; admin, office)
 *   /m/jobs/tablet               My jobs (field screen: jobs on this tablet, and mine to take out)
 *   /m/jobs/tablet/:checkoutId   The job on the tablet (Add time, Add note, Take photo, Finish job)
 *   The field screens read and write only shell's offline store (@/lib/offline), so they open
 *   with no signal; seam agreed by mail with shell 2026-12-07.
 */
export function JobsRoutes() {
  return (
    <Routes>
      <Route index element={<JobsList />} />
      <Route path="new" element={<JobForm />} />
      <Route path="job/:jobId" element={<JobPage />} />
      <Route path="job/:jobId/edit" element={<JobForm />} />
      <Route path="job/:jobId/done" element={<MarkDone />} />
      <Route path="job/:jobId/work-orders/new" element={<WorkOrderForm />} />
      <Route path="job/:jobId/work-orders/:number" element={<WorkOrderPage />} />
      <Route path="job/:jobId/work-orders/:number/edit" element={<WorkOrderForm />} />
      <Route path="job/:jobId/permits/new" element={<PermitForm />} />
      <Route path="job/:jobId/permits/:permitId" element={<PermitForm />} />
      <Route path="types" element={<JobTypes />} />
      <Route path="types/new" element={<JobTypeForm />} />
      <Route path="types/:typeId" element={<JobTypeForm />} />
      <Route path="tablet" element={<MyJobs />} />
      <Route path="tablet/:checkoutId" element={<TabletJob />} />
      {/* A made-up address says so (shell's shared page, explore phase 5 #19), not the list. */}
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { JOB_TYPES_ROUTE, JOBS_BASE, paths } from "./paths";
export { JobsList } from "./JobsList";
export { JobPage } from "./JobPage";
export { JobForm } from "./JobForm";
export { MarkDone } from "./MarkDone";
export { JobTypes, JobTypeForm } from "./JobTypes";
export { MyJobs, OfflineBanner, TabletJob } from "./Tablet";
