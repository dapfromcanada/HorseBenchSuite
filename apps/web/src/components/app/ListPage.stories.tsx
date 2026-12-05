import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { AppFrame } from "./AppFrame";
import { FormMessage } from "./FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "./ListPage";
import { buildMenu } from "./menu";
import { StatusBadge } from "./StatusBadge";

const meta: Meta<typeof ListPage> = { title: "app/ListPage", component: ListPage };
export default meta;
type Story = StoryObj<typeof ListPage>;

const user = { businessName: "Grand River Machine & Repair", fullName: "Dana Whitfield", roleName: "Admin" };
const menu = buildMenu([{ code: "sample1", name: "Module 1", core: true }], true);
const rows = [
  { name: "First step", done: true, note: "" },
  { name: "Second step", done: false, note: "Add a phone number." },
];

function Page() {
  return (
    <ListPage
      title="Setup"
      intro="Finish each step in order."
      table={
        <ListTable head={["Step", "Status", "What's missing", ""]}>
          {rows.map((r) => (
            <tr key={r.name}>
              <ListCell className="font-semibold">{r.name}</ListCell>
              <ListCell>
                <StatusBadge tone={r.done ? "done" : "todo"} label={r.done ? "Done" : "Not done"} />
              </ListCell>
              <ListCell className="text-text-muted">{r.note}</ListCell>
              <ListCell className="text-right">
                <Button variant="neutral">{r.done ? "Change" : "Start"}</Button>
              </ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((r) => (
            <ListCard
              key={r.name}
              title={r.name}
              badge={<StatusBadge tone={r.done ? "done" : "todo"} label={r.done ? "Done" : "Not done"} />}
              facts={r.note || null}
              actions={<Button variant="neutral">{r.done ? "Change" : "Start"}</Button>}
            />
          ))}
        </ListCards>
      }
    />
  );
}

/** Desktop: a table. */
export const Desktop: Story = { render: () => <AppFrame user={user} menu={menu} layout="desktop"><Page /></AppFrame> };

/** Touch: the same rows as cards. */
export const Touch: Story = { render: () => <AppFrame user={user} menu={menu} layout="touch"><Page /></AppFrame> };

/** No rows: plain words instead. */
export const Empty: Story = {
  render: () => (
    <AppFrame user={user} menu={menu} layout="desktop">
      <ListPage title="Setup" table={null} cards={null} empty={<FormMessage>There&apos;s nothing to set up.</FormMessage>} />
    </AppFrame>
  ),
};
