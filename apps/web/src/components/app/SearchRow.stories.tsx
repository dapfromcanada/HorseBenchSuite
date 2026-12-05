import type { Meta, StoryObj } from "@storybook/react-vite";
import { useState } from "react";
import { CheckboxField } from "./ChoiceFields";
import { SearchRow } from "./SearchRow";

const meta: Meta<typeof SearchRow> = { title: "app/SearchRow", component: SearchRow };
export default meta;
type Story = StoryObj<typeof SearchRow>;

function WithFilter() {
  const [text, setText] = useState("");
  const [archived, setArchived] = useState(false);
  return (
    <SearchRow value={text} onChange={setText} label="Search by name or phone">
      <CheckboxField id="show-archived" label="Show archived" checked={archived} onChange={(e) => setArchived(e.target.checked)} />
    </SearchRow>
  );
}

function SearchOnly() {
  const [text, setText] = useState("");
  return <SearchRow value={text} onChange={setText} label="Search by name" />;
}

/** A search box and one filter. */
export const Default: Story = { render: () => <WithFilter /> };

/** A search box only. */
export const NoFilters: Story = { render: () => <SearchOnly /> };
