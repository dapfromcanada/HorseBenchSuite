import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { AppFrame, BottomBar, SideMenu, SignedOutFrame, TopBar } from "./AppFrame";
import { FORM_ID, FormPage, ReadOnlyField } from "./FormPage";
import { buildMenu } from "./menu";

const user = { businessName: "Grand River Machine & Repair", fullName: "Priya Raman", roleName: "Office" };

// Made-up modules: the app's real list only ever comes from foundation_my_modules().
const sample = (n: number) =>
  Array.from({ length: n }, (_, i) => ({ code: `sample${i + 1}`, name: `Module ${i + 1}`, core: i < 3 }));
const short = buildMenu(sample(2), false);
const long = buildMenu(sample(8), true);

function Page() {
  return (
    <FormPage title="Home" actions={<Button variant="neutral">Sign out</Button>}>
      <ReadOnlyField label="Business" value={user.businessName} />
      <ReadOnlyField label="Your name" value={user.fullName} />
      <ReadOnlyField label="Your role" value={user.roleName} />
    </FormPage>
  );
}

const meta: Meta<typeof AppFrame> = { title: "app/AppFrame", component: AppFrame };
export default meta;
type Story = StoryObj<typeof AppFrame>;

/** Desktop (mouse): top bar and side menu. */
export const Desktop: Story = { render: () => <AppFrame user={user} menu={long} layout="desktop"><Page /></AppFrame> };

/** Touch: top bar, the page's buttons above the bottom bar, on the right. */
export const Touch: Story = { render: () => <AppFrame user={user} menu={short} layout="touch"><Page /></AppFrame> };

/** Touch with more than 5 items: the first 4, then "More" (tap it to open the rest). */
export const TouchWithMore: Story = { render: () => <AppFrame user={user} menu={long} layout="touch"><Page /></AppFrame> };

/** Signed out (Sign in and the password screens): no top bar, no menu. */
export const SignedOutDesktop: Story = {
  render: () => (
    <SignedOutFrame layout="desktop">
      <FormPage title="Sign in" actions={<Button variant="main" type="submit" form={FORM_ID}>Sign in</Button>}>
        <span />
      </FormPage>
    </SignedOutFrame>
  ),
};

export const SignedOutTouch: Story = {
  render: () => (
    <SignedOutFrame layout="touch">
      <FormPage title="Sign in" actions={<Button variant="main" type="submit" form={FORM_ID}>Sign in</Button>}>
        <span />
      </FormPage>
    </SignedOutFrame>
  ),
};

export const TopBarOnly: Story = { render: () => <TopBar user={user} /> };
export const SideMenuOnly: Story = { render: () => <SideMenu items={long} /> };
export const BottomBarOnly: Story = { render: () => <BottomBar items={short} /> };
export const BottomBarWithMore: Story = { render: () => <BottomBar items={long} /> };
