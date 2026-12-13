import { useCallback, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import {
  ListCard,
  ListCards,
  ListCell,
  ListPage,
  ListTable,
} from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadLocations, saveError, useLoad, useMe } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { PriceSwitch } from "./PriceSwitch";
import { SCREEN_WORDS, OneAtATime } from "./rules";

/**
 * The setup step's screen (SPEC "Setup step": at least one stock location; the screen offers
 * "Shop"), at /m/inventory/setup. Lists the business's stock locations and adds one: the box is
 * filled with "Shop" while there are none. After adding, the setup list is asked again
 * (refreshSetup), so its "Parts" row turns done. "Go to Parts" opens the list, to add parts
 * (by hand) and "Import parts" opens the import. Under the box: the admin's switch "Techs can
 * see part prices" (PriceSwitch).
 */
export function PartsSetup() {
  const me = useMe();
  const { refreshSetup } = useSession();
  const navigate = useNavigate();
  const load = useCallback(() => loadLocations(), []);
  const { state, reload, refresh } = useLoad(
    load,
    "PARTS-SETUP",
    "Stock locations",
    "We couldn't find the stock locations.",
  );
  const [name, setName] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  // One save at a time: a second click in the same instant does nothing (click-through E8).
  // Above the early return: a hook must run on every render.
  const gate = useRef(new OneAtATime());

  if (state.status !== "ready") {
    return (
      <ListPage
        title="Stock locations"
        testId="screen-parts-setup"
        actions={
          state.status === "failed" ? (
            <Button onClick={() => void reload()}>Try again</Button>
          ) : null
        }
        table={null}
        cards={null}
        empty={
          state.status === "failed" ? (
            <ErrorBox error={state.error} />
          ) : (
            <Note>Loading…</Note>
          )
        }
      />
    );
  }
  const locations = state.data;
  const shown = name ?? (locations.length ? "" : "Shop");

  const add = async () => {
    if (busy) return;
    setError(null);
    const n = shown.trim();
    if (!n) {
      setError(
        makeError(
          SCREEN_WORDS.name,
          "PARTS-SETUP-CHECK",
          "Stock locations",
          me.business,
        ),
      );
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db()
        .from("inventory_locations")
        .insert({ name: n });
      if (e) {
        setError(
          saveError(
            e,
            "location",
            "PARTS-SETUP-ADD",
            "Stock locations",
            me.business,
          ),
        );
        return;
      }
      setName("");
      await refresh();
      await refreshSetup();
    } catch {
      setError(
        makeError(
          CANT_REACH_MESSAGE,
          "PARTS-SETUP-NETWORK",
          "Stock locations",
          me.business,
        ),
      );
    } finally {
      setBusy(false);
    }
  };

  const badge = (archived: boolean) =>
    archived ? <StatusBadge tone="neutral" label="Archived" /> : null;

  return (
    <ListPage
      title="Stock locations"
      testId="screen-parts-setup"
      intro={SCREEN_WORDS.addLocation}
      actions={
        <>
          {me.canChange ? (
            <Button
              variant="neutral"
              onClick={() => void navigate(paths.importParts)}
            >
              Import parts
            </Button>
          ) : null}
          <Button variant="neutral" onClick={() => void navigate(paths.parts)}>
            Go to Parts
          </Button>
        </>
      }
      search={
        me.canChange ? (
          <div className="flex flex-col gap-6">
            <form
              className="flex flex-wrap items-end gap-4"
              noValidate
              onSubmit={(e) => {
                e.preventDefault();
                void gate.current.run(add);
              }}
            >
              <div className="min-w-0 flex-1">
                <Field
                  id="location-name"
                  label="New location"
                  value={shown}
                  onChange={(e) => setName(e.target.value)}
                  autoComplete="off"
                />
              </div>
              <Button variant="main" type="submit" disabled={busy}>
                {busy ? "Adding…" : "Add location"}
              </Button>
              {error ? (
                <div className="w-full">
                  <ErrorBox error={error} />
                </div>
              ) : null}
            </form>
            <PriceSwitch />
          </div>
        ) : (
          <Note>Only the office can change stock.</Note>
        )
      }
      empty={
        locations.length ? undefined : (
          <Note testId="locations-empty">{SCREEN_WORDS.noLocations}</Note>
        )
      }
      table={
        <ListTable head={["Location", "Status"]}>
          {locations.map((l) => (
            <tr key={l.id} data-testid="location-row">
              <ListCell>{l.name}</ListCell>
              <ListCell>{badge(l.archived)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {locations.map((l) => (
            <ListCard
              key={l.id}
              testId="location-card"
              title={l.name}
              badge={badge(l.archived)}
            />
          ))}
        </ListCards>
      }
    />
  );
}
