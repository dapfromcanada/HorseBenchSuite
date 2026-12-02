import type { StorybookConfig } from "@storybook/react-vite";

// The component catalog (GUI_Standards.md §9, §12). Every component in src/components/app/
// and src/components/ui/ has a story; each story shows light and dark side by side.
const config: StorybookConfig = {
  stories: ["../src/**/*.stories.@(ts|tsx)"],
  framework: { name: "@storybook/react-vite", options: {} },
  core: { disableTelemetry: true },
};

export default config;
