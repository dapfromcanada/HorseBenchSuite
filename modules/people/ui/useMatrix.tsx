import { useCallback, useEffect, useState, type ReactNode } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { loadMatrix, type Matrix } from "./data";
import { todayIn } from "./peopleRules";

export type Loaded = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; m: Matrix; today: string };

/** Who is looking: their id, role code and business name (for error details). */
export function useMe() {
  const { state, refreshSetup } = useSession();
  const me = state.status === "signed-in" ? state.me : null;
  return { me, business: me?.businessName ?? null, refreshSetup };
}

/** Loads the business's people, kinds and certifications; `reload` after a change. */
export function useMatrix(screen: string, code: string) {
  const { business } = useMe();
  const [loaded, setLoaded] = useState<Loaded>({ status: "loading" });
  const reload = useCallback(async () => {
    setLoaded((l) => (l.status === "ready" ? l : { status: "loading" }));
    try {
      const m = await loadMatrix();
      setLoaded({ status: "ready", m, today: todayIn(m.timeZone) });
    } catch {
      setLoaded({ status: "failed", error: makeError(CANT_REACH_MESSAGE, code, screen, business) });
    }
  }, [business, code, screen]);
  useEffect(() => {
    void reload();
  }, [reload]);
  return { loaded, reload };
}

/** The loading and load-failed states every people screen shows (GUI_Standards.md §13). */
export function NotReady({ loaded, retry }: { loaded: Loaded; retry: () => void }): ReactNode {
  if (loaded.status === "loading") return <FormMessage>Loading…</FormMessage>;
  if (loaded.status === "failed")
    return (
      <div className="flex flex-col gap-4">
        <ErrorBox error={loaded.error} />
        <div>
          <Button variant="neutral" onClick={retry}>
            Try again
          </Button>
        </div>
      </div>
    );
  return null;
}
