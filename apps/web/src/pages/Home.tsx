import { useState } from "react";
import { FormPage, ReadOnlyField } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { Me } from "@/lib/session";

/**
 * Home placeholder (modules/foundation/SPEC.md, "Screens"): business name, your name, your
 * role, "Sign out". The "Finish setting up" part needs setup_steps (slice d) and isn't here yet.
 */
export function Home({ me, onSignOut }: { me: Me; onSignOut: () => Promise<void> }) {
  const [busy, setBusy] = useState(false);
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
      <ReadOnlyField label="Business" value={me.businessName} testId="home-business" />
      <ReadOnlyField label="Your name" value={me.fullName} testId="home-name" />
      <ReadOnlyField label="Your role" value={me.roleName} testId="home-role" />
    </FormPage>
  );
}
