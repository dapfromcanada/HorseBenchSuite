import { vendorsShown } from "@modules/customers/ui";
import { useEffect, useState } from "react";
import { currentClient } from "@/lib/supabase";

/**
 * What the Settings page offers this person (slice 5.4; the overseer's choice B, 2026-12-21):
 *   vendors   `vendors` (foundation_caller_can) while work orders are on (vendorsShown()).
 *   admin     Permissions and Work orders, as on the Setup page.
 * `any` decides whether the menu shows Settings at all: a tech without `vendors` sees none.
 * `mayVendors` is `vendors` alone: whether the Vendors screens open at all (work orders off or not).
 *
 * Until the database answers (or with no signal) the built-in default decides, as customers'
 * screens do: admin and office have `vendors`, a tech hasn't. Hiding is only tidiness: the database
 * still refuses vendor changes without `vendors`.
 */
export type SettingsOffer = { vendors: boolean; mayVendors: boolean; admin: boolean; any: boolean };

export function useSettingsOffer(role: string | null | undefined): SettingsOffer {
  const [canVendors, setCanVendors] = useState<boolean | null>(null);
  const [shown, setShown] = useState<boolean | null>(null);
  useEffect(() => {
    setCanVendors(null);
    setShown(null);
    if (!role) return;
    const client = currentClient();
    if (!client) return;
    let live = true;
    client.rpc("foundation_caller_can", { permission: "vendors" }).then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setCanVendors(data);
      },
      () => undefined,
    );
    vendorsShown().then(
      (v) => live && setShown(v),
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [role]);
  const admin = role === "owner";
  const mayVendors = canVendors ?? (role === "owner" || role === "office");
  const vendors = mayVendors && shown !== false;
  return { vendors, mayVendors, admin, any: vendors || admin };
}
