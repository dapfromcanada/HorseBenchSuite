import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { AppFrame, type Hand } from "./AppFrame";
import { ListCard, ListCards, ListPage } from "./ListPage";
import { buildMenu } from "./menu";
import { PageActions } from "./PageActions";

const meta: Meta<typeof PageActions> = { title: "app/PageActions", component: PageActions };
export default meta;
type Story = StoryObj<typeof PageActions>;

// Made-up content: the layout only.
const user = { businessName: "Sample Business", fullName: "Sam Sample", roleName: "Admin" };
const menu = buildMenu([{ code: "sample1", name: "Module 1", core: true }], true);

/** A list page whose buttons go through PageActions (ListPage's `actions`), main button last. */
function Page() {
  return (
    <ListPage
      title="Sample things"
      actions={
        <>
          <Button variant="neutral">Import things</Button>
          <Button variant="main">Add thing</Button>
        </>
      }
      table={null}
      cards={
        <ListCards>
          <ListCard title="Thing one" facts="Two facts about it" />
          <ListCard title="Thing two" facts="Two facts about it" />
        </ListCards>
      }
    />
  );
}

function Framed({ layout, hand }: { layout: "desktop" | "touch"; hand?: Hand }) {
  return (
    <AppFrame user={user} menu={menu} layout={layout} hand={hand}>
      <Page />
    </AppFrame>
  );
}

/** Desktop: the buttons stay beside the title, the main button last (on the right). */
export const Desktop: Story = { render: () => <Framed layout="desktop" /> };

/** Touch, right-handed: bottom right above the menu, the main button nearest the thumb. */
export const TouchRightHanded: Story = { render: () => <Framed layout="touch" hand="right" /> };

/** Touch, left-handed: mirrored, bottom left, the main button nearest the thumb. */
export const TouchLeftHanded: Story = { render: () => <Framed layout="touch" hand="left" /> };

/** Many buttons on a narrow screen: they wrap, the main button stays last and nearest the thumb. */
export const TouchManyButtons: Story = {
  render: () => (
    <AppFrame user={user} menu={menu} layout="touch" hand="right">
      <ListPage
        title="Sample thing"
        actions={
          <>
            <Button variant="neutral">Archive</Button>
            <Button variant="neutral">Delete</Button>
            <Button variant="neutral">Edit thing</Button>
            <Button variant="main">Add part</Button>
          </>
        }
        table={null}
        cards={<ListCards><ListCard title="Part one" /></ListCards>}
      />
    </AppFrame>
  ),
};
