import type { Meta, StoryObj } from "@storybook/react-vite";
import { Button } from "@/components/ui/button";
import { AppFrame, BottomBar, SideMenu, SignedOutFrame, TopBar } from "./AppFrame";
import { FORM_ID, FormPage, ReadOnlyField } from "./FormPage";

const user = { businessName: "Grand River Machine & Repair", fullName: "Priya Raman", roleName: "Office" };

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
export const Desktop: Story = { render: () => <AppFrame user={user} layout="desktop"><Page /></AppFrame> };

/** Touch: top bar, the page's buttons above the bottom bar, on the right. */
export const Touch: Story = { render: () => <AppFrame user={user} layout="touch"><Page /></AppFrame> };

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
export const SideMenuOnly: Story = { render: () => <SideMenu /> };
export const BottomBarOnly: Story = { render: () => <BottomBar /> };
