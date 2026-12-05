import { Navigate, Route, Routes } from "react-router";
import { JobForm } from "./JobForm";
import { JobPage } from "./JobPage";
import { JobsList } from "./JobsList";
import { JobTypeForm, JobTypes } from "./JobTypes";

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
 *   /m/jobs/types                Job types (List page) + the first job number; the setup step's screen
 *   /m/jobs/types/new            Add job type (Form; admin, office)
 *   /m/jobs/types/:typeId        Edit job type (Form; admin, office)
 */
export function JobsRoutes() {
  return (
    <Routes>
      <Route index element={<JobsList />} />
      <Route path="new" element={<JobForm />} />
      <Route path="job/:jobId" element={<JobPage />} />
      <Route path="job/:jobId/edit" element={<JobForm />} />
      <Route path="types" element={<JobTypes />} />
      <Route path="types/new" element={<JobTypeForm />} />
      <Route path="types/:typeId" element={<JobTypeForm />} />
      <Route path="*" element={<Navigate to="/m/jobs" replace />} />
    </Routes>
  );
}

export { JOB_TYPES_ROUTE, JOBS_BASE, paths } from "./paths";
export { JobsList } from "./JobsList";
export { JobPage } from "./JobPage";
export { JobForm } from "./JobForm";
export { JobTypes, JobTypeForm } from "./JobTypes";
