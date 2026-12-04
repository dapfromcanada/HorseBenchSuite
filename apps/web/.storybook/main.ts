import type { StorybookConfig } from "@storybook/react-vite";

// The component catalog (GUI_Standards.md §9, §12). Every component in src/components/app/
// and src/components/ui/ has a story; each story shows light and dark side by side.
const config: StorybookConfig = {
  stories: ["../src/**/*.stories.@(ts|tsx)"],
  framework: { name: "@storybook/react-vite", options: {} },
  core: { disableTelemetry: true },
  // Stories never connect to a database, so they need no connection settings: drop the app's
  // settings check (vite.config.ts, "hbs-app-mode").
  viteFinal: (cfg) => ({
    ...cfg,
    plugins: (cfg.plugins ?? []).flat().filter((p) => !(p && typeof p === "object" && "name" in p && p.name === "hbs-app-mode")),
  }),
};

export default config;
