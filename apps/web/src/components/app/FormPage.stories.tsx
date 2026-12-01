import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { ErrorBox } from "./ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage, ReadOnlyField } from "./FormPage";

const meta: Meta<typeof FormPage> = { title: "app/FormPage", component: FormPage };
export default meta;
type Story = StoryObj<typeof FormPage>;

const actions = (
  <>
    <Button variant="neutral">Cancel</Button>
    <Button variant="main" type="submit" form={FORM_ID}>
      Save password
    </Button>
  </>
);

export const Fields: Story = {
  render: () => (
    <FormPage title="Set password" actions={actions}>
      <Field id="a" label="New password" type="password" hint="10 characters or more." />
      <Field id="b" label="New password again" type="password" />
    </FormPage>
  ),
};

export const FieldErrors: Story = {
  render: () => (
    <FormPage title="Set password" actions={actions}>
      <Field id="a" label="New password" type="password" defaultValue="short" error="Use 10 characters or more." />
      <Field id="b" label="New password again" type="password" error="The two passwords don't match." />
    </FormPage>
  ),
};

export const WithErrorBox: Story = {
  render: () => (
    <FormPage title="Sign in" actions={<Button variant="main">Sign in</Button>}>
      <ErrorBox
        error={{ message: "Email or password is wrong.", code: "SIGNIN-WRONG", at: new Date("2026-12-01T14:05:09Z"), screen: "Sign in", business: null }}
      />
      <Field id="e" label="Email" type="email" />
    </FormPage>
  ),
};

export const MessageAndReadOnly: Story = {
  render: () => (
    <FormPage title="Home" actions={<Button variant="neutral">Sign out</Button>}>
      <FormMessage>If that email has an account, we sent a reset link.</FormMessage>
      <ReadOnlyField label="Business" value="Grand River Machine & Repair" />
    </FormPage>
  ),
};
