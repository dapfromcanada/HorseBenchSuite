import { useCallback, useEffect, useState } from "react";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";

export const WORK_ORDERS_SETTING_ROUTE = "/settings/work-orders";
const TITLE = "Work orders";
export const WORK_ORDERS_ADMIN_ONLY = "Only an admin can change the work orders setting. Ask your admin.";
export const WORK_ORDERS_INTRO =
  "With work orders on, a job can be split into work orders, each with its own day, supervisor and crew.";
export const WORK_ORDERS_LABEL = "Use work orders";
export const WORK_ORDERS_SAVED = "Saved.";
/** jobs_set_work_orders_on's own refusal (modules/jobs), shown as the database says it. */
const REFUSED = "You can't change the work orders setting. Only an admin can.";
const NOT_SAVED = "We couldn't save the setting. Try again.";

type Loaded = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready" };

/**
 * Settings, Work orders (Phase 5 slice 5.2, oversight/SPEC_DRAFT_5_2_work_orders.md, "Screens"):
 * the shop's "Work orders" on or off, on by default. Admin only; anyone else sees
 * WORK_ORDERS_ADMIN_ONLY. Reads jobs_work_orders_on() and saves through jobs_set_work_orders_on
 * (jobs' functions: admin only, own business). "Saved." only after reading the setting back.
 * Reached from the Setup list's footer, beside Permissions.
 */
export function WorkOrdersSetting() {
  const { state } = useSession();
  const me = state.status === "signed-in" ? state.me : null;
  const business = me?.businessName ?? null;
  const isAdmin = me?.role === "owner";

  const [loaded, setLoaded] = useState<Loaded>({ status: "loading" });
  const [saved, setSaved] = useState(true);
  const [isOn, setIsOn] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const readSetting = async (): Promise<boolean> => {
    const client = currentClient();
    if (!client) throw new Error("not connected");
    const { data, error: e } = await client.rpc("jobs_work_orders_on");
    if (e) throw e;
    return data !== false;
  };

  const load = useCallback(async () => {
    setLoaded({ status: "loading" });
    try {
      const now = await readSetting();
      setSaved(now);
      setIsOn(now);
      setLoaded({ status: "ready" });
    } catch {
      setLoaded({ status: "failed", error: makeError(CANT_REACH_MESSAGE, "WO-LOAD", TITLE, business) });
    }
  }, [business]);

  useEffect(() => {
    if (isAdmin) void load();
  }, [isAdmin, load]);

  if (!isAdmin) {
    return (
      <FormPage title={TITLE} testId="screen-work-orders-setting">
        <FormMessage>{WORK_ORDERS_ADMIN_ONLY}</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "loading") {
    return (
      <FormPage title={TITLE} testId="screen-work-orders-setting">
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "failed") {
    return (
      <FormPage
        title={TITLE}
        testId="screen-work-orders-setting"
        actions={
          <Button variant="neutral" onClick={() => void load()}>
            Try again
          </Button>
        }
      >
        <ErrorBox error={loaded.error} />
      </FormPage>
    );
  }

  const save = async () => {
    if (busy) return;
    setNotice(null);
    setError(null);
    if (isOn === saved) {
      setNotice(WORK_ORDERS_SAVED);
      return;
    }
    setBusy(true);
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      const { error: e } = await client.rpc("jobs_set_work_orders_on", { is_on: isOn });
      if (e) {
        const known = e.message === REFUSED;
        setError(makeError(known ? REFUSED : NOT_SAVED, known ? "WO-REFUSED" : `WO-${e.code ?? "FAILED"}`, TITLE, business));
        return;
      }
      const now = await readSetting();
      setSaved(now);
      if (now === isOn) setNotice(WORK_ORDERS_SAVED);
      else setError(makeError(NOT_SAVED, "WO-NOT-SAVED", TITLE, business));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "WO-NETWORK", TITLE, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={TITLE}
      testId="screen-work-orders-setting"
      onSubmit={() => void save()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
          {busy ? "Saving…" : "Save"}
        </Button>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {notice ? <FormMessage>{notice}</FormMessage> : null}
      <p className="m-0 text-body text-text-muted">{WORK_ORDERS_INTRO}</p>
      <CheckboxField
        id="work-orders-on"
        label={WORK_ORDERS_LABEL}
        checked={isOn}
        disabled={busy}
        onChange={(e) => {
          setNotice(null);
          setIsOn(e.target.checked);
        }}
      />
    </FormPage>
  );
}
