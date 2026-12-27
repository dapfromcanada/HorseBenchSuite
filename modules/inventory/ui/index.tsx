import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { ImportParts } from "./ImportParts";
import { PartForm } from "./PartForm";
import { PartPage } from "./PartPage";
import { PartsList } from "./PartsList";
import { PartsSetup } from "./PartsSetup";
import { ToBuyPage } from "./ToBuyPage";

/**
 * Parts' screens (module inventory; the shop-facing word is "Parts"), for the app shell
 * (apps/web) to import as "@modules/inventory/ui". Agreed with shell by mail, 2026-12-09.
 *
 *   InventoryRoutes    every Parts screen, under /m/inventory (the shell wires
 *                      <Route path="/m/inventory/*" element={<InventoryRoutes />} />, signed in,
 *                      module on). Each screen checks the role itself (a tech sees read-only
 *                      pages); the database is the real lock.
 *   PARTS_SETUP_ROUTE  "/m/inventory/setup", the setup step's screen
 *   JobPartsTab        the body of the "Parts" tab on jobs' Job page (agreed with jobs by mail,
 *                      2026-12-09); jobs shows the tab only when the module is on
 *   WorkOrderParts     the Parts section of jobs' Work order page (slice 5.3): the work order's
 *                      parts and "Put parts on this work order" (needs 'stock'); module on only
 *   ToBuyTab           the "To buy" tab of jobs' Work order page (slice 5.7): the work order's
 *                      to-buy lines; Add (people on it, planners), Mark ordered / received, Cancel
 *                      (needs 'buy'); module on only
 *   ToBuyPage          Inventory -> To buy (/m/inventory/buy): every open line, by vendor
 *
 *   /m/inventory                  Parts (List page)
 *   /m/inventory/new              Add part (Form; admin, office)
 *   /m/inventory/import           Import parts (Form, then a preview list; admin, office)
 *   /m/inventory/part/:partId     Part (Detail page): Receive, Count, Edit, Archive
 *   /m/inventory/part/:partId/edit  Edit part (Form; admin, office)
 *   /m/inventory/setup            Stock locations (the setup step's screen)
 *   /m/inventory/buy              To buy (slice 5.7): open to-buy lines grouped by vendor
 *   anything else under it        the shared "We couldn't find that page." (explore phase 5 #19),
 *                                 address kept as typed
 */
export function InventoryRoutes() {
  return (
    <Routes>
      <Route index element={<PartsList />} />
      <Route path="new" element={<PartForm />} />
      <Route path="import" element={<ImportParts />} />
      <Route path="part/:partId" element={<PartPage />} />
      <Route path="part/:partId/edit" element={<PartForm />} />
      <Route path="setup" element={<PartsSetup />} />
      <Route path="buy" element={<ToBuyPage />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { PARTS_BASE, PARTS_SETUP_ROUTE, paths } from "./paths";
export { JobPartsTab } from "./JobPartsTab";
export { WorkOrderParts } from "./WorkOrderParts";
export { ToBuyTab } from "./ToBuyTab";
export { ToBuyPage } from "./ToBuyPage";
export { PartsList } from "./PartsList";
export { PartPage } from "./PartPage";
export { PartForm } from "./PartForm";
export { PartsSetup } from "./PartsSetup";
export { ImportParts } from "./ImportParts";
