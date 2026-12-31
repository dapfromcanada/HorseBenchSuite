// First: read what an invite or reset link brought, before the Supabase client clears it.
import "./lib/link";
// Before the router: its Back listener must run first (GUI_Standards §10, leaving a form asks first).
import "./components/app/LeaveGuard";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { BrowserRouter } from "react-router";
import { App } from "./App";
import { installOfflineApp } from "./lib/offline/install";
import { SessionProvider } from "./lib/session";
import { startTheme } from "./lib/theme";
import "./styles/index.css";

startTheme();
installOfflineApp();

const root = document.getElementById("root");
if (!root) throw new Error("index.html has no #root");

createRoot(root).render(
  <StrictMode>
    <BrowserRouter>
      <SessionProvider>
        <App />
      </SessionProvider>
    </BrowserRouter>
  </StrictMode>,
);
