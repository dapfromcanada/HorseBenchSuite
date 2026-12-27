import { useState } from "react";
import { useNavigate } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { addKind, Refused, setArchived, setTracks, type Kind } from "./data";
import { canEdit, checkKindName, holdersCell, holdersHead, holdersWords, kindBadge, MESSAGES, validOn } from "./peopleRules";
import { paths } from "./paths";
import { NotReady, useMatrix, useMe } from "./useMatrix";

const SCREEN = "Certification types";

/**
 * Certifications (List page): the kinds the business tracks, how many people hold each (valid
 * today), archived or in use; "Add certification type"; Archive / Bring back. Also the setup
 * step's screen (docs/CONTRACTS.md §9): "We don't track certifications" is saved here, and the
 * same screen changes it later. Admin and office change things; others only look.
 */
export function Certifications() {
  const { me, business, refreshSetup } = useMe();
  const { loaded, reload } = useMatrix(SCREEN, "KINDS-LOAD");
  const navigate = useNavigate();
  const editor = canEdit(me?.role);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const run = async (key: string, code: string, work: () => Promise<unknown>) => {
    if (busy) return;
    setBusy(key);
    setError(null);
    setNotice(null);
    try {
      await work();
      await reload();
      await refreshSetup();
      setNotice("Saved.");
    } catch (e) {
      setError(
        e instanceof Refused ? makeError(e.message, `${code}-REFUSED`, SCREEN, business) : makeError(CANT_REACH_MESSAGE, code, SCREEN, business),
      );
    } finally {
      setBusy(null);
    }
  };

  const notReady = NotReady({ loaded, retry: () => void reload() });
  const ready = loaded.status === "ready" ? loaded : null;
  const kinds = ready?.m.kinds ?? [];
  const seesOthers = ready?.m.certsOn ?? false;
  const holders = (k: Kind) =>
    ready ? ready.m.certs.filter((c) => c.kindId === k.id && validOn(c.issuedOn, c.expiresOn, ready.today)).length : 0;
  const archiveButton = (k: Kind) =>
    editor ? (
      <Button
        variant="neutral"
        disabled={busy !== null}
        onClick={() => void run(k.id, "KINDS-ARCHIVE", () => setArchived(k.id, !k.archived))}
      >
        {k.archived ? "Bring back" : "Archive"}
      </Button>
    ) : null;
  const badge = (k: Kind) => {
    const b = kindBadge(k.archived);
    return <StatusBadge tone={b.tone} label={b.label} />;
  };

  return (
    <ListPage
      title={SCREEN}
      testId="screen-kinds"
      actions={
        editor ? (
          <Button variant="main" onClick={() => void navigate(paths.addKind)}>
            Add certification type
          </Button>
        ) : null
      }
      search={
        // Not in the intro: that is a <p>, and these are blocks.
        <div className="flex flex-col gap-4 text-body text-text-muted">
          {error ? <ErrorBox error={error} /> : null}
          {notice ? <FormMessage>{notice}</FormMessage> : null}
          {ready && editor ? (
            <CheckboxField
              id="no-tracking"
              label="We don't track certifications"
              disabled={busy !== null}
              checked={ready.m.tracks === false}
              onChange={(e) => void run("tracks", "KINDS-TRACKS", () => setTracks(!e.target.checked))}
            />
          ) : null}
        </div>
      }
      empty={
        notReady ??
        (kinds.length === 0 ? (
          <FormMessage>
            {editor ? "No certification types yet. Add the ones your people hold, or tick \"We don't track certifications\"." : "No certification types yet."}
          </FormMessage>
        ) : undefined)
      }
      table={
        <ListTable head={editor ? ["Name", "Status", holdersHead(me?.role, seesOthers), ""] : ["Name", "Status", holdersHead(me?.role, seesOthers)]}>
          {kinds.map((k) => (
            <tr key={k.id} data-testid="kind-row">
              <ListCell className="[overflow-wrap:anywhere]">{k.name}</ListCell>
              <ListCell>{badge(k)}</ListCell>
              <ListCell className="text-right">{holdersCell(me?.role, holders(k), seesOthers)}</ListCell>
              {editor ? <ListCell className="text-right">{archiveButton(k)}</ListCell> : null}
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {kinds.map((k) => (
            <ListCard
              key={k.id}
              testId="kind-card"
              title={<span className="[overflow-wrap:anywhere]">{k.name}</span>}
              badge={badge(k)}
              facts={holdersWords(me?.role, holders(k), seesOthers)}
              actions={archiveButton(k)}
            />
          ))}
        </ListCards>
      }
    />
  );
}

/** Add certification type (Form layout): Name (needed, unique in any case), Notes. */
export function CertificationKindForm() {
  const { me, business, refreshSetup } = useMe();
  const { loaded, reload } = useMatrix("Add certification type", "KIND-LOAD");
  const navigate = useNavigate();
  const [name, setName] = useState("");
  const [notes, setNotes] = useState("");
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const screen = "Add certification type";

  if (!canEdit(me?.role)) {
    return (
      <FormPage title={screen} testId="screen-kind-form">
        <FormMessage>{MESSAGES.onlyAdminOffice}</FormMessage>
      </FormPage>
    );
  }
  const notReady = NotReady({ loaded, retry: () => void reload() });
  if (notReady || loaded.status !== "ready") {
    return (
      <FormPage title={screen} testId="screen-kind-form">
        {notReady}
      </FormPage>
    );
  }
  const problem = checkKindName(name, loaded.m.kinds);

  const save = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    if (problem) {
      setError(makeError(`Fix these, then save again: ${problem}`, "KIND-CHECK", screen, business));
      return;
    }
    setBusy(true);
    try {
      await addKind(name.trim(), notes.trim() || null);
      await refreshSetup();
      void navigate(paths.kinds);
    } catch (e) {
      setError(
        e instanceof Refused ? makeError(e.message, "KIND-REFUSED", screen, business) : makeError(CANT_REACH_MESSAGE, "KIND-SAVE", screen, business),
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={screen}
      testId="screen-kind-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.kinds)}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save certification type"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="kind-name"
        label="Name"
        error={touched ? problem : null}
        value={name}
        onChange={(e) => setName(e.target.value)}
        onBlur={() => setTouched(true)}
      />
      <Field id="kind-notes" label="Notes" value={notes} onChange={(e) => setNotes(e.target.value)} />
    </FormPage>
  );
}
