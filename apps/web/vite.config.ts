import { fileURLToPath, URL } from "node:url";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// 127.0.0.1:3000 is the address Supabase Auth sends invite and reset links back to
// (supabase/config.jsonc, auth.site_url and additional_redirect_urls).
export default defineConfig({
  plugins: [react(), tailwindcss()],
  resolve: {
    alias: {
      "@": fileURLToPath(new URL("./src", import.meta.url)),
      // Module screens live in modules/<name>/ui/ (root CLAUDE.md).
      "@modules": fileURLToPath(new URL("../../modules", import.meta.url)),
    },
  },
  server: { host: "127.0.0.1", port: 3000, strictPort: true },
  preview: { host: "127.0.0.1", port: 3000, strictPort: true },
});
