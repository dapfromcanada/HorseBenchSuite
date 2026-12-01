import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "./button";
import { Input } from "./input";
import { Label } from "./label";

const meta: Meta = { title: "ui/Controls" };
export default meta;
type Story = StoryObj;

export const Buttons: Story = {
  render: () => (
    <div className="flex flex-wrap items-center gap-3">
      <Button variant="main">Save job</Button>
      <Button variant="neutral">Cancel</Button>
      <Button variant="link">Forgot password?</Button>
      <Button variant="main" disabled>
        Saving…
      </Button>
    </div>
  ),
};

export const InputWithLabel: Story = {
  render: () => (
    <div className="flex max-w-form flex-col gap-2">
      <Label htmlFor="x">Email</Label>
      <Input id="x" type="email" placeholder="you@example.test" />
      <Label htmlFor="y">Invalid</Label>
      <Input id="y" aria-invalid defaultValue="not an email" />
    </div>
  ),
};
