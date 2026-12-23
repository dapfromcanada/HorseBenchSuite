import { useEffect, useState } from "react";
import { currentClient } from "@/lib/supabase";

/**
 * Whether the menu offers Parts -> To buy (slice 5.7, Derek 2026-12-23; spec "Inventory -> To buy
 * (new menu item, with `buy`)"): foundation_caller_can('buy'). The item sits under Parts (menu.ts
 * `under`), so it shows only while Parts does: with the inventory add-on off there's no item.
 *
 * Until the database answers (or with no signal) the built-in defaults decide, as Quotes does:
 * an admin and an office person have `buy`, a tech hasn't. Hiding is only tidiness: the To buy page
 * says so itself, and the database refuses ordering and receiving without `buy`.
 */
export function useBuyOffer(role: string | null | undefined): boolean {
  const [canBuy, setCanBuy] = useState<boolean | null>(null);
  useEffect(() => {
    if (!role) {
      setCanBuy(null);
      return;
    }
    const client = currentClient();
    if (!client) return;
    let live = true;
    client.rpc("foundation_caller_can", { permission: "buy" }).then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setCanBuy(data);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [role]);
  return canBuy ?? (role === "owner" || role === "office");
}
