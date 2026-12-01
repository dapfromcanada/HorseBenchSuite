import type { Meta, StoryObj } from "@storybook/react-vite";
import { ErrorBox } from "./ErrorBox";

const at = new Date("2026-12-01T14:05:09Z");

const meta: Meta<typeof ErrorBox> = { title: "app/ErrorBox", component: ErrorBox };
export default meta;
type Story = StoryObj<typeof ErrorBox>;

export const SignedOut: Story = {
  args: {
    error: { message: "Email or password is wrong.", code: "SIGNIN-WRONG", at, screen: "Sign in", business: null },
  },
};

export const SignedIn: Story = {
  args: {
    error: {
      message: "We couldn't save your password. Try again.",
      code: "SETPW-FAILED",
      at,
      screen: "Set password",
      business: "Grand River Machine & Repair",
    },
  },
};
