import type { Meta, StoryObj } from "@storybook/react-vite";
import { StatusBadge } from "./StatusBadge";

const meta: Meta<typeof StatusBadge> = { title: "app/StatusBadge", component: StatusBadge };
export default meta;
type Story = StoryObj<typeof StatusBadge>;

export const Done: Story = { args: { tone: "done", label: "Done" } };
export const NotDone: Story = { args: { tone: "todo", label: "Not done" } };
export const Both: Story = {
  render: () => (
    <div className="flex gap-3">
      <StatusBadge tone="done" label="Done" />
      <StatusBadge tone="todo" label="Not done" />
    </div>
  ),
};
