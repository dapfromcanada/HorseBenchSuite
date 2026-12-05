import { useState } from "react";
import { useNavigate } from "react-router";
import { FormMessage, FormPage, ReadOnlyField } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { Me } from "@/lib/session";

export const STILL_SETTING_UP = "Your admin is still setting up the business.";

/**
 * Home placeholder (modules/foundation/SPEC.md, "Screens"): business name, your name, your
 * role, "Sign out". While a required setup step isn't done, an admin sees "Finish setting up"
 * (to the Setup list); others see "Your admin is still setting up the business."
 */
export function Home({ me, unfinished, onSignOut }: { me: Me; unfinished: boolean; onSignOut: () => Promise<void> }) {
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);
  const isAdmin = me.role === "owner";
  return (
    <FormPage
      title="Home"
      testId="screen-home"
      actions={
        <Button
          variant="neutral"
          disabled={busy}
          onClick={() => {
            setBusy(true);
            void onSignOut().finally(() => setBusy(false));
          }}
        >
          Sign out
        </Button>
      }
    >
      {unfinished ? (
        isAdmin ? (
          <div data-testid="home-setup" className="flex flex-col items-start gap-2">
            <FormMessage>The business isn&apos;t set up yet.</FormMessage>
            <Button variant="neutral" onClick={() => void navigate("/setup")}>
              Finish setting up
            </Button>
          </div>
        ) : (
          <div data-testid="home-setup">
            <FormMessage>{STILL_SETTING_UP}</FormMessage>
          </div>
        )
      ) : null}
      <ReadOnlyField label="Business" value={me.businessName} testId="home-business" />
      <ReadOnlyField label="Your name" value={me.fullName} testId="home-name" />
      <ReadOnlyField label="Your role" value={me.roleName} testId="home-role" />
    </FormPage>
  );
}
