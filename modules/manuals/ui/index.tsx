import { Navigate, Route, Routes } from "react-router";
import { AddManual } from "./AddManual";
import { ManualDetail } from "./ManualDetail";
import { ManualsPage } from "./ManualsPage";

/**
 * manuals' screens, for the app shell (apps/web) to import as "@modules/manuals/ui".
 *
 *   ManualsRoutes  every manuals screen, under /m/manuals (the shell wires
 *                  <Route path="/m/manuals/*" element={<ManualsRoutes />} />, signed in, module on).
 *                  Each screen checks the `manuals` switch itself; the database is the real lock.
 *
 *   /m/manuals            Manuals (everyone): list, search the pages, Ask the manuals
 *   /m/manuals/add        Add manual (the `manuals` switch); anyone else sees why not
 *   /m/manuals/:id        One manual; ?page=N opens that page (search hits and answers link here)
 *
 * The Add form calls the converter (modules/manuals/service, POST /convert) at
 * VITE_HBS_MANUALS_URL; Ask calls the ai service (POST /manuals/ask) at VITE_HBS_AI_URL.
 */
export function ManualsRoutes() {
  return (
    <Routes>
      <Route index element={<ManualsPage />} />
      <Route path="add" element={<AddManual />} />
      <Route path=":id" element={<ManualDetail />} />
      <Route path="*" element={<Navigate to="/m/manuals" replace />} />
    </Routes>
  );
}

export { MANUALS_BASE, manualsPaths } from "./paths";
export { AddManual } from "./AddManual";
export { ManualDetail } from "./ManualDetail";
export { AskPanel, ManualsPage } from "./ManualsPage";
