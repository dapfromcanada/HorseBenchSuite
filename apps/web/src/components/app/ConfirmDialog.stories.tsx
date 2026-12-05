import type { Meta, StoryObj } from "@storybook/react-vite";
import { ConfirmDialog } from "./ConfirmDialog";
import { makeError } from "@/lib/errors";
import { ErrorBox } from "./ErrorBox";

const meta: Meta<typeof ConfirmDialog> = { title: "app/ConfirmDialog", component: ConfirmDialog };
export default meta;
type Story = StoryObj<typeof ConfirmDialog>;

const base = {
  title: "Delete Sample thing?",
  message: "Sample thing will be deleted. This can't be undone.",
  confirmLabel: "Delete thing",
  busy: false,
  onConfirm: () => undefined,
  onCancel: () => undefined,
};

/** Asks first and names the thing. */
export const Default: Story = { args: base };

/** Its own words for both buttons, where Cancel would be unclear (cancelling a job). */
export const OwnCancelWords: Story = {
  args: { ...base, title: "Cancel job 1001?", message: "The job stays in the list, marked Cancelled.",
          confirmLabel: "Cancel job", cancelLabel: "Keep job" },
};

/** While the delete runs: both buttons wait. */
export const Busy: Story = { args: { ...base, busy: true } };

/** The delete was refused: the error box shows in the dialog. */
export const Refused: Story = {
  render: () => (
    <ConfirmDialog {...base}>
      <ErrorBox
        error={makeError("This thing is used by a job, so it can't be deleted. Archive it instead.", "SAMPLE-USED", "Sample", "Sample Business")}
      />
    </ConfirmDialog>
  ),
};
