import { useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage, ReadOnlyField } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import type { Me } from "@/lib/session";

export const STILL_SETTING_UP = "Your admin is still setting up the business.";

/**
 * Home placeholder (modules/foundation/SPEC.md, "Screens"): business name, your name, your
 * role, "Sign out". While a required setup step isn't done, an admin sees "Finish setting up"
 * (to the Setup list); others see "Your admin is still setting up the business."
 * Sign out is refused while a tablet holds work the server hasn't answered (slice (j)):
 * "1 job isn't synced yet. Connect to the internet first."
 */
export function Home({ me, unfinished, onSignOut }: { me: Me; unfinished: boolean; onSignOut: () => Promise<string | null> }) {
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);
  const [refused, setRefused] = useState<AppError | null>(null);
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
            setRefused(null);
            void onSignOut()
              .then((why) => setRefused(why ? makeError(why, "SIGNOUT-UNSYNCED", "Home", me.businessName) : null))
              .finally(() => setBusy(false));
          }}
        >
          Sign out
        </Button>
      }
    >
      {refused ? <ErrorBox error={refused} /> : null}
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
