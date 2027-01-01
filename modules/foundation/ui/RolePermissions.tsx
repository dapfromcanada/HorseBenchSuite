import { useCallback, useEffect, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { useAskBeforeLeaving } from "./leaveGuard";
import {
  ADMIN_ONLY,
  builtIn,
  changesToSave,
  choiceOptions,
  DATABASE_MESSAGES,
  defaultLabel,
  formFromRows,
  INTRO,
  key,
  ROLES,
  SAVED,
  SCREEN,
  sameForm,
  shownPermissions,
  type Choice,
  type Form,
  type PermissionRow,
  type ShopDefaultRow,
} from "./rolePermissionsRules";

type Loaded = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; perms: PermissionRow[] };

/**
 * Settings, Permissions (modules/foundation/SPEC.md, "Phase 5, slice 5.1: roles and switches").
 * The shop's default for each role, office and tech: per permission, "Default (on/off)" (the
 * built-in default), On or Off. Admin only; anyone else sees ADMIN_ONLY. A person's own switch
 * (people's Permissions tab) beats these; an admin always has every permission. An add-on's
 * permission shows only while the business has the add-on on.
 *
 * Saves each changed choice through foundation_set_role_permission (admin only, own business,
 * audited), then reads the shop defaults back: "Saved." only after the database confirms.
 * Route: the shell's Settings, Permissions.
 */
export function RolePermissions() {
  const { state } = useSession();
  const me = state.status === "signed-in" ? state.me : null;
  const business = me?.businessName ?? null;
  const isAdmin = me?.role === "owner";

  const [loaded, setLoaded] = useState<Loaded>({ status: "loading" });
  const [saved, setSaved] = useState<Form>({});
  const [form, setForm] = useState<Form>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const readShop = async (perms: PermissionRow[]) => {
    const client = currentClient();
    if (!client) throw new Error("not connected");
    // Row rules give only the signed-in person's own business.
    const { data, error: e } = await client.from("client_role_permissions").select("role, permission, is_on");
    if (e) throw e;
    return formFromRows(perms, (data ?? []) as ShopDefaultRow[]);
  };

  const load = useCallback(async () => {
    setLoaded({ status: "loading" });
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      const { data, error: e } = await client
        .from("foundation_permissions")
        .select("code, label, sort_order, office_default, tech_default, add_on");
      if (e) throw e;
      const { data: on, error: onError } = await client.rpc("foundation_my_modules");
      if (onError) throw onError;
      const modulesOn = ((on ?? []) as { code: string }[]).map((m) => m.code);
      const perms = shownPermissions((data ?? []) as PermissionRow[], modulesOn);
      const f = await readShop(perms);
      setSaved(f);
      setForm(f);
      setLoaded({ status: "ready", perms });
    } catch {
      setLoaded({ status: "failed", error: makeError(CANT_REACH_MESSAGE, "PERM-LOAD", SCREEN, business) });
    }
  }, [business]);

  useEffect(() => {
    if (isAdmin) void load();
  }, [isAdmin, load]);

  const dirty = loaded.status === "ready" && !sameForm(form, saved);
  useAskBeforeLeaving(dirty && !busy);

  if (!isAdmin) {
    return (
      <FormPage title={SCREEN} testId="screen-role-permissions">
        <FormMessage>{ADMIN_ONLY}</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "loading") {
    return (
      <FormPage title={SCREEN} testId="screen-role-permissions">
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "failed") {
    return (
      <FormPage
        title={SCREEN}
        testId="screen-role-permissions"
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

  const perms = loaded.perms;

  const save = async () => {
    if (busy) return;
    setNotice(null);
    setError(null);
    const changes = changesToSave(perms, saved, form);
    if (!changes.length) {
      setNotice(SAVED);
      return;
    }
    setBusy(true);
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      for (const c of changes) {
        const { error: e } = await client.rpc("foundation_set_role_permission", {
          role: c.role,
          permission: c.permission,
          is_on: c.isOn,
        });
        if (e) {
          const known = DATABASE_MESSAGES.find((m) => e.message === m);
          setError(
            makeError(
              known ?? "We couldn't save the permissions. Try again.",
              known ? "PERM-REFUSED" : `PERM-${e.code ?? "FAILED"}`,
              SCREEN,
              business,
            ),
          );
          // Show what the database really holds now (some changes may have been saved).
          const now = await readShop(perms);
          setSaved(now);
          return;
        }
      }
      const now = await readShop(perms);
      setSaved(now);
      setForm(now);
      if (sameForm(now, form)) {
        setNotice(SAVED);
      } else {
        setError(makeError("We couldn't save the permissions. Try again.", "PERM-NOT-SAVED", SCREEN, business));
      }
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PERM-NETWORK", SCREEN, business));
    } finally {
      setBusy(false);
    }
  };

  const change = (k: string, value: string) => {
    setNotice(null);
    setForm((f) => ({ ...f, [k]: value as Choice }));
  };

  return (
    <FormPage
      title={SCREEN}
      testId="screen-role-permissions"
      onSubmit={() => void save()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
          {busy ? "Saving…" : "Save permissions"}
        </Button>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {notice ? <FormMessage>{notice}</FormMessage> : null}
      <p className="m-0 text-body text-text-muted">{INTRO}</p>
      {perms.map((p) => (
        <fieldset key={p.code} className="m-0 flex flex-col gap-3 border-0 p-0" data-testid={`perm-${p.code}`}>
          <legend className="mb-2 p-0 text-body font-semibold text-text">{p.label}</legend>
          <div className="grid gap-3 sm:grid-cols-2">
            {ROLES.map(({ role, label }) => (
              <SelectField
                key={role}
                id={`perm-${p.code}-${role}`}
                label={label}
                placeholder={defaultLabel(builtIn(p, role))}
                options={choiceOptions()}
                value={form[key(role, p.code)] ?? ""}
                disabled={busy}
                onChange={(e) => change(key(role, p.code), e.target.value)}
              />
            ))}
          </div>
        </fieldset>
      ))}
    </FormPage>
  );
}
