import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { CheckboxField, SelectField } from "./ChoiceFields";
import { FORM_ID, FormPage } from "./FormPage";

const meta: Meta<typeof SelectField> = { title: "app/ChoiceFields", component: SelectField };
export default meta;
type Story = StoryObj<typeof SelectField>;

const options = [
  { value: "AB", label: "Alberta" },
  { value: "ON", label: "Ontario" },
  { value: "QC", label: "Quebec" },
];
const actions = (
  <Button variant="main" type="submit" form={FORM_ID}>
    Save business details
  </Button>
);

export const Fields: Story = {
  render: () => (
    <FormPage title="Business details" actions={actions}>
      <SelectField id="a" label="Province or territory" placeholder="Choose a province or territory" options={options} />
      <SelectField id="b" label="Province or territory" placeholder="Choose a province or territory" options={options} defaultValue="ON" hint="Where the business is." />
      <CheckboxField id="c" label="Not registered for GST/HST" />
      <CheckboxField id="d" label="Not registered for GST/HST" defaultChecked />
    </FormPage>
  ),
};

export const WithError: Story = {
  render: () => (
    <FormPage title="Business details" actions={actions}>
      <SelectField
        id="a"
        label="Province or territory"
        placeholder="Choose a province or territory"
        options={options}
        error="Province must be a Canadian province or territory."
      />
    </FormPage>
  ),
};
