import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { AskPage } from "./AskPage";
import { UsagePage } from "./UsagePage";

/**
 * ai's screens, for the app shell (apps/web) to import as "@modules/ai/ui".
 *
 *   AiRoutes  every ai screen, under /m/ai (the shell wires
 *             <Route path="/m/ai/*" element={<AiRoutes />} />, signed in, module on). Each screen
 *             checks the role itself; the service and the database are the real lock.
 *
 *   /m/ai          Ask (everyone): question, answer, "How I got this", my past questions
 *   /m/ai/usage    Usage (admin): this month per person; anyone else sees why not
 *   anything else  the shell's NotFound ("We couldn't find that page.")
 *
 * The Ask page calls the AI service (modules/ai/service, POST /ask) at VITE_HBS_AI_URL.
 */
export function AiRoutes() {
  return (
    <Routes>
      <Route index element={<AskPage />} />
      <Route path="usage" element={<UsagePage />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { AI_BASE, aiPaths } from "./paths";
export { AskPage } from "./AskPage";
export { UsagePage } from "./UsagePage";
