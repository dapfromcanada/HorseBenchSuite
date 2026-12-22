import { useEffect, useState } from "react";
import { currentClient } from "@/lib/supabase";

/**
 * Whether the menu offers Money -> Quotes (slice 5.5, money's routes note 2026-12-21): both
 *   foundation_caller_can('quotes')   the signed-in person may work on quotes, and
 *   money_quotes_required()           the business has "Quotes required" on.
 * The item itself sits under Money (menu.ts `under`), so it shows only while Money does.
 *
 * Until the database answers (or with no signal) the built-in defaults decide, as Settings does:
 * an admin and an office person have `quotes`, a tech hasn't, and "Quotes required" starts on.
 * `refresh` asks again: the app passes whether Money settings is open, so turning "Quotes
 * required" off there shows in the menu once you leave it. Hiding is only tidiness: the Quote
 * pages say so themselves, and the database refuses quote rows without `quotes`.
 */
export function useQuotesOffer(role: string | null | undefined, refresh: unknown): boolean {
  const [canQuote, setCanQuote] = useState<boolean | null>(null);
  const [required, setRequired] = useState<boolean | null>(null);
  useEffect(() => {
    if (!role) {
      setCanQuote(null);
      setRequired(null);
      return;
    }
    const client = currentClient();
    if (!client) return;
    let live = true;
    client.rpc("foundation_caller_can", { permission: "quotes" }).then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setCanQuote(data);
      },
      () => undefined,
    );
    client.rpc("money_quotes_required").then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setRequired(data);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [role, refresh]);
  const may = canQuote ?? (role === "owner" || role === "office");
  return may && (required ?? true);
}
