import { Navigate, Route, Routes } from "react-router";
import { InvoicePage } from "./InvoicePage";
import { InvoicesList } from "./InvoicesList";
import { LineForm } from "./LineForm";
import { MoneySettings } from "./MoneySettings";
import { PaymentForm } from "./PaymentForm";
import { PrintInvoice } from "./PrintInvoice";

/**
 * money's screens, for the app shell (apps/web) to import as "@modules/money/ui".
 *
 *   MoneyRoutes           every money screen, under /m/money (the shell wires
 *                         <Route path="/m/money/*" element={<MoneyRoutes />} />, signed in;
 *                         money is core). Office only: a tech is told so on each screen, and the
 *                         database shows them nothing.
 *   MONEY_BASE            "/m/money"
 *   MONEY_SETTINGS_ROUTE  "/m/money/settings", the setup step's screen
 *   JobInvoice            the piece on jobs' Job page (seam agreed by mail 2026-12-09)
 *
 *   /m/money                                  Invoices (List page)
 *   /m/money/invoice/:invoiceId               Invoice (Detail page)
 *   /m/money/invoice/:invoiceId/line/new      Add line (Form; drafts)
 *   /m/money/invoice/:invoiceId/line/:lineId  Change line (Form; drafts)
 *   /m/money/invoice/:invoiceId/payment       Record payment (Form; approved)
 *   /m/money/invoice/:invoiceId/print         Print (page for printing)
 *   /m/money/settings                         Money settings (Form; the setup step's screen)
 */
export function MoneyRoutes() {
  return (
    <Routes>
      <Route index element={<InvoicesList />} />
      <Route path="invoice/:invoiceId" element={<InvoicePage />} />
      <Route path="invoice/:invoiceId/line/new" element={<LineForm />} />
      <Route path="invoice/:invoiceId/line/:lineId" element={<LineForm />} />
      <Route path="invoice/:invoiceId/payment" element={<PaymentForm />} />
      <Route path="invoice/:invoiceId/print" element={<PrintInvoice />} />
      <Route path="settings" element={<MoneySettings />} />
      <Route path="*" element={<Navigate to="/m/money" replace />} />
    </Routes>
  );
}

export { MONEY_BASE, MONEY_SETTINGS_ROUTE, paths } from "./paths";
export { JobInvoice } from "./JobInvoice";
export { InvoicesList } from "./InvoicesList";
export { InvoicePage } from "./InvoicePage";
export { MoneySettings } from "./MoneySettings";
export { PrintInvoice } from "./PrintInvoice";
