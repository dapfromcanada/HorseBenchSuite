import type { Meta, StoryObj } from "@storybook/react-vite";
import { StatusBadge } from "./StatusBadge";

const meta: Meta<typeof StatusBadge> = { title: "app/StatusBadge", component: StatusBadge };
export default meta;
type Story = StoryObj<typeof StatusBadge>;

export const Done: Story = { args: { tone: "done", label: "Done" } };
export const NotDone: Story = { args: { tone: "todo", label: "Not done" } };
export const Expired: Story = { args: { tone: "danger", label: "Expired" } };
export const Archived: Story = { args: { tone: "neutral", label: "Archived" } };
export const AllTones: Story = {
  render: () => (
    <div className="flex gap-3">
      <StatusBadge tone="done" label="Done" />
      <StatusBadge tone="todo" label="Not done" />
      <StatusBadge tone="danger" label="Expired" />
      <StatusBadge tone="neutral" label="Archived" />
    </div>
  ),
};
