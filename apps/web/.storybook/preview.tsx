import type { Decorator, Preview } from "@storybook/react-vite";
import { MemoryRouter } from "react-router";
import "../src/styles/index.css";

// Every story is shown twice, light and dark, in the Standard skin (GUI_Standards.md §9, §12).
// A new skin adds one more entry to SKINS; the components don't change.
const SKINS = ["standard"] as const;
const MODES = ["light", "dark"] as const;

const lightAndDark: Decorator = (Story) => (
  <MemoryRouter>
    <div className="flex flex-col gap-4">
      {SKINS.flatMap((skin) =>
        MODES.map((mode) => (
          <section
            key={`${skin}-${mode}`}
            data-skin={skin}
            data-theme={mode}
            aria-label={`${skin} ${mode}`}
            className="bg-background p-6 text-text"
          >
            <p className="m-0 mb-3 text-note text-text-muted">
              {skin} · {mode}
            </p>
            <Story />
          </section>
        )),
      )}
    </div>
  </MemoryRouter>
);

const preview: Preview = {
  decorators: [lightAndDark],
  parameters: { layout: "fullscreen" },
};

export default preview;
