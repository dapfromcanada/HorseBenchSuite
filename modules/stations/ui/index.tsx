import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { BadgeForm } from "./BadgeForm";
import { LiveBoard } from "./LiveBoard";
import { StationForm } from "./StationForm";
import { StationPage } from "./StationPage";
import { StationsList } from "./StationsList";

/**
 * Stations' screens (slice 6.2), for the app shell to import as "@modules/stations/ui".
 *
 *   StationsRoutes   every screen under /m/stations (the shell wires
 *                    <Route path="/m/stations/*" element={<StationsRoutes />} />, signed in, module on)
 *   KioskPage        /kiosk: full screen, outside the app frame, no sign-in (a device key only)
 *   WorkOrderScans   the "Scans" piece of jobs' Work order page: <WorkOrderScans workOrderId=... />
 *
 *   /m/stations                Stations (List page) and Badges; the setup step's screen
 *   /m/stations/new            Add station (Form)
 *   /m/stations/station/:id    Station (Detail page): keys, Make key (shown once), last 50 scans
 *   /m/stations/badge          Set badge (Form)
 *   /m/stations/live           Live board (Dashboard)
 */
export function StationsRoutes() {
  return (
    <Routes>
      <Route index element={<StationsList />} />
      <Route path="new" element={<StationForm />} />
      <Route path="station/:stationId" element={<StationPage />} />
      <Route path="badge" element={<BadgeForm />} />
      <Route path="live" element={<LiveBoard />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { KIOSK_ROUTE, STATIONS_BASE, STATIONS_SETUP_ROUTE, paths } from "./paths";
export { KioskPage } from "./KioskPage";
export { WorkOrderScans } from "./WorkOrderScans";
export { LiveBoard } from "./LiveBoard";
export { StationsList } from "./StationsList";
