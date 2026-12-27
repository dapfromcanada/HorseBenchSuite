import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { InvoicePage } from "./InvoicePage";
import { InvoicesList } from "./InvoicesList";
import { LineForm } from "./LineForm";
import { MoneySettings } from "./MoneySettings";
import { PaymentForm } from "./PaymentForm";
import { PrintInvoice } from "./PrintInvoice";
import { PrintQuote } from "./PrintQuote";
import { QuoteForm } from "./QuoteForm";
import { PlannedWorkOrderForm, QuoteLineForm } from "./QuoteLineForm";
import { QuotePage } from "./QuotePage";
import { QuotesList } from "./QuotesList";
import { StepForm } from "./StepForm";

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
 *
 * Slice 5.5, quotes and change orders (`quotes` only; hidden when Quotes required is off):
 *   JobChangeOrders       the "Change orders" tab piece on jobs' Job page
 *   MONEY_QUOTES_ROUTE    "/m/money/quotes", the menu item Money -> Quotes
 *
 *   /m/money/quotes                                   Quotes (List page)
 *   /m/money/quotes/new                               New quote (Form)
 *   /m/money/quotes/:quoteId                          Quote (Detail page)
 *   /m/money/quotes/:quoteId/edit                     Change quote (Form; drafts)
 *   /m/money/quotes/:quoteId/line/new|:lineId         Add / Change line (Form; drafts)
 *   /m/money/quotes/:quoteId/work-order/new|:plannedId Add / Change expected work order (Form; drafts)
 *   /m/money/quotes/:quoteId/print                    Print
 *   /m/money/job/:jobId/change-order/new              New change order (Form; open jobs)
 *   /m/money/change-orders/:changeOrderId             Change order (Detail page), and the same
 *                                                     edit, line, work-order and print pages
 *
 * Slice 5.6, billing in steps (`billing`; jobs made from a quote):
 *   JobBilling            the "Billing" piece on jobs' Job page: props { jobId, jobNumber }
 *   QuotedVsActual        the "Quoted vs actual" tab on jobs' Job page: props { jobId, jobNumber }
 *   OutsideBilling        the piece on jobs' Work order page: props { workOrderId, workOrderNumber, kind }
 *                         (shows nothing unless kind is "outside")
 *
 *   /m/money/job/:jobId/deposit/new           Make deposit invoice (Form)
 *   /m/money/job/:jobId/progress/new          Make progress invoice (Form)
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
      <Route path="quotes" element={<QuotesList />} />
      <Route path="quotes/new" element={<QuoteForm kind="quote" />} />
      <Route path="quotes/:quoteId" element={<QuotePage kind="quote" />} />
      <Route path="quotes/:quoteId/edit" element={<QuoteForm kind="quote" />} />
      <Route path="quotes/:quoteId/line/new" element={<QuoteLineForm />} />
      <Route path="quotes/:quoteId/line/:lineId" element={<QuoteLineForm />} />
      <Route path="quotes/:quoteId/work-order/new" element={<PlannedWorkOrderForm />} />
      <Route path="quotes/:quoteId/work-order/:plannedId" element={<PlannedWorkOrderForm />} />
      <Route path="quotes/:quoteId/print" element={<PrintQuote kind="quote" />} />
      <Route path="job/:jobId/change-order/new" element={<QuoteForm kind="change_order" />} />
      <Route path="change-orders/:changeOrderId" element={<QuotePage kind="change_order" />} />
      <Route path="change-orders/:changeOrderId/edit" element={<QuoteForm kind="change_order" />} />
      <Route path="change-orders/:changeOrderId/line/new" element={<QuoteLineForm />} />
      <Route path="change-orders/:changeOrderId/line/:lineId" element={<QuoteLineForm />} />
      <Route path="change-orders/:changeOrderId/work-order/new" element={<PlannedWorkOrderForm />} />
      <Route path="change-orders/:changeOrderId/work-order/:plannedId" element={<PlannedWorkOrderForm />} />
      <Route path="change-orders/:changeOrderId/print" element={<PrintQuote kind="change_order" />} />
      <Route path="job/:jobId/deposit/new" element={<StepForm kind="deposit" />} />
      <Route path="job/:jobId/progress/new" element={<StepForm kind="progress" />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { MONEY_BASE, MONEY_QUOTES_ROUTE, MONEY_SETTINGS_ROUTE, paths } from "./paths";
export { JobChangeOrders } from "./JobChangeOrders";
export { QuotesList } from "./QuotesList";
export { QuotePage } from "./QuotePage";
export { JobInvoice } from "./JobInvoice";
export { JobBilling } from "./JobBilling";
export { QuotedVsActual } from "./QuotedVsActual";
export { OutsideBilling } from "./OutsideBilling";
export { InvoicesList } from "./InvoicesList";
export { InvoicePage } from "./InvoicePage";
export { MoneySettings } from "./MoneySettings";
export { PrintInvoice } from "./PrintInvoice";
