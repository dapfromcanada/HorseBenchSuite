import { resolve } from "node:path";
import { fileURLToPath, URL } from "node:url";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig, loadEnv, type Plugin } from "vite";
import { appMode } from "./src/lib/app-mode";

// Where the settings file (.env.local) is read from. Normally this folder; the Playwright runs
// point each test server at its own folder (hosted, self-hosted) with HBS_ENV_DIR.
const here = fileURLToPath(new URL(".", import.meta.url));
const envDir = process.env.HBS_ENV_DIR ? resolve(here, process.env.HBS_ENV_DIR) : here;

/**
 * The settings check (modules/foundation/SPEC.md, "Two modes"): hosted (directory address only)
 * or self-hosted (database address only). Both, neither, half a pair or a non-public key stops
 * the build and the dev server with a plain message. Storybook drops this plugin (.storybook/main.ts).
 */
export function appModeCheck(): Plugin {
  return {
    name: "hbs-app-mode",
    config(_config, { mode }) {
      const m = appMode(loadEnv(mode, envDir, "VITE_"));
      if (m.kind === "broken") {
        throw new Error(`HorseBenchSuite settings (${envDir}): ${m.problem}`);
      }
    },
  };
}

// 127.0.0.1:3000 is the address Supabase Auth sends invite and reset links back to
// (supabase/config.jsonc, auth.site_url and additional_redirect_urls).
export default defineConfig({
  envDir,
  plugins: [appModeCheck(), react(), tailwindcss()],
  resolve: {
    // Module screens (modules/<name>/ui/) sit outside apps/web, with no node_modules above them:
    // resolve these packages from apps/web, one copy each (measured by foundation: without it
    // Rollup can't find "react/jsx-runtime" from modules/foundation/ui).
    dedupe: [
      "react",
      "react-dom",
      "react-router",
      "@supabase/supabase-js",
      "@radix-ui/react-label",
      "@radix-ui/react-slot",
      "lucide-react",
      "clsx",
      "tailwind-merge",
      "class-variance-authority",
    ],
    alias: {
      "@": fileURLToPath(new URL("./src", import.meta.url)),
      // Module screens live in modules/<name>/ui/ (root CLAUDE.md).
      "@modules": fileURLToPath(new URL("../../modules", import.meta.url)),
    },
  },
  server: { host: "127.0.0.1", port: 3000, strictPort: true },
  preview: { host: "127.0.0.1", port: 3000, strictPort: true },
});
