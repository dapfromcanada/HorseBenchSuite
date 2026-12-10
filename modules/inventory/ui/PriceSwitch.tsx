import { useCallback, useState } from "react";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, must, saveError, useLoad, useMe } from "./data";
import { Note } from "./parts";
import { PRICE_MESSAGES, SCREEN_WORDS } from "./rules";

const SCREEN = "Stock locations";

/**
 * "Techs can see part prices" (SPEC "Part prices and techs", Derek 2026-12-10), on the Parts setup
 * screen. Off to start. Only an admin changes it (inventory_set_techs_see_prices; the database
 * refuses anyone else with "Only an admin can change this."). The office sees it, greyed. The
 * database itself hides the numbers: this box only says which way it is.
 */
export function PriceSwitch() {
  const me = useMe();
  const load = useCallback(async () => must(await db().rpc("inventory_techs_see_prices")) === true, []);
  const { state, refresh } = useLoad(load, "PARTS-PRICES", SCREEN, "We couldn't find the setting.");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  if (!me.canChange) return null;
  if (state.status === "failed") return <ErrorBox error={state.error} />;
  if (state.status !== "ready") return null;

  const change = async (see: boolean) => {
    setError(null);
    setBusy(true);
    try {
      const { error: e } = await db().rpc("inventory_set_techs_see_prices", { see });
      if (e) {
        setError(saveError(e, "setting", "PARTS-PRICES-SAVE", SCREEN, me.business));
        return;
      }
      await refresh();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PARTS-PRICES-NETWORK", SCREEN, me.business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="flex flex-col gap-2" data-testid="parts-price-switch">
      <CheckboxField
        id="techs-see-prices"
        label="Techs can see part prices"
        checked={state.data}
        disabled={!me.isAdmin || busy}
        onChange={(e) => void change(e.target.checked)}
      />
      <Note>{me.isAdmin ? SCREEN_WORDS.pricesHow : PRICE_MESSAGES.adminOnly}</Note>
      {error ? <ErrorBox error={error} /> : null}
    </div>
  );
}
