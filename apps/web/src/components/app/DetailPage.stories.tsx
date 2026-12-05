import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { AppFrame } from "./AppFrame";
import { DetailPage } from "./DetailPage";
import { FormMessage } from "./FormPage";
import { ListCard, ListCards } from "./ListPage";
import { buildMenu } from "./menu";
import { StatusBadge } from "./StatusBadge";

const meta: Meta<typeof DetailPage> = { title: "app/DetailPage", component: DetailPage };
export default meta;
type Story = StoryObj<typeof DetailPage>;

// Made-up content: the layout only.
const user = { businessName: "Sample Business", fullName: "Sam Sample", roleName: "Admin" };
const menu = buildMenu([{ code: "sample1", name: "Module 1", core: true }], true);

function Page() {
  return (
    <DetailPage
      title="Sample thing"
      badge={<StatusBadge tone="done" label="Active" />}
      actions={
        <>
          <Button variant="neutral">Archive thing</Button>
          <Button variant="main">Edit thing</Button>
        </>
      }
      facts={[
        { label: "Contact", value: "Sam Sample" },
        { label: "Phone", value: "555-0100" },
        { label: "Address", value: "1 Sample St, Sampletown" },
      ]}
      tabs={[
        {
          id: "parts",
          label: "Parts",
          content: (
            <ListCards>
              <ListCard title="Part one" facts="Two facts about it" />
              <ListCard title="Part two" badge={<StatusBadge tone="neutral" label="Archived" />} />
            </ListCards>
          ),
        },
        { id: "notes", label: "Notes", content: <FormMessage>No notes yet.</FormMessage> },
      ]}
    />
  );
}

/** Desktop: the facts in a side panel on the right. */
export const Desktop: Story = { render: () => <AppFrame user={user} menu={menu} layout="desktop"><Page /></AppFrame> };

/** Touch: the facts become the first card, above the tabs. */
export const Touch: Story = { render: () => <AppFrame user={user} menu={menu} layout="touch"><Page /></AppFrame> };
