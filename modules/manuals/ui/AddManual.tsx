import { useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { makeError } from "@/lib/errors";
import { useOnline } from "@/lib/offline";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { addManual, readManual, specMessage, useCanManage, useLeaveGuard, useMe } from "./data";
import { manualsPaths } from "./paths";
import { checkFile, checkMakeModel, checkTitle, MESSAGES, WORDS, type ConvertResult } from "./rules";

const SCREEN = "Add manual";

type Problems = { title?: string | null; make?: string | null; model?: string | null; file?: string | null };

/**
 * Add manual (SPEC "Screens": Form): title, make, model, PDF file. "Add manual" saves the row,
 * uploads the file and asks the converter to read it; the form shows "Processing…" until it is
 * ready or failed with the reason. Each field is checked when left and again on Save; the
 * database and the converter check everything again. A person without the `manuals` switch sees
 * the spec's words instead of the form.
 */
export function AddManual() {
  const navigate = useNavigate();
  const online = useOnline();
  const canManage = useCanManage();
  const { business } = useMe();
  const [title, setTitle] = useState("");
  const [make, setMake] = useState("");
  const [model, setModel] = useState("");
  const [file, setFile] = useState<File | null>(null);
  const [problems, setProblems] = useState<Problems>({});
  const [busy, setBusy] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [done, setDone] = useState<{ id: string; result: ConvertResult } | null>(null);

  useLeaveGuard(!done && !busy && (title !== "" || make !== "" || model !== "" || file !== null));

  const check = (): Problems => ({
    title: checkTitle(title),
    make: checkMakeModel(make),
    model: checkMakeModel(model),
    file: checkFile(file),
  });

  const save = async () => {
    if (busy || !online || !file) {
      if (!file) setProblems((p) => ({ ...p, file: checkFile(null) }));
      return;
    }
    const found = check();
    setProblems(found);
    if (Object.values(found).some(Boolean)) return;
    setBusy(true);
    setSaveError(null);
    try {
      setDone(await addManual({ title, make, model, file }));
    } catch (e) {
      setSaveError(specMessage(e) ?? CANT_REACH_MESSAGE);
    }
    setBusy(false);
  };

  const tryAgain = async () => {
    if (!done || busy) return;
    setBusy(true);
    setDone({ id: done.id, result: await readManual(done.id) });
    setBusy(false);
  };

  if (!canManage) {
    return (
      <FormPage
        title={WORDS.addTitle}
        testId="screen-manuals-add"
        actions={
          <Button variant="neutral" onClick={() => void navigate(manualsPaths.list)}>
            {WORDS.backToManuals}
          </Button>
        }
      >
        <FormMessage>{MESSAGES.cant}</FormMessage>
      </FormPage>
    );
  }

  if (busy && !done) {
    return (
      <FormPage title={WORDS.addTitle} testId="screen-manuals-add">
        <FormMessage>{WORDS.processing}</FormMessage>
      </FormPage>
    );
  }

  if (done) {
    const r = done.result;
    return (
      <FormPage
        title={WORDS.addTitle}
        testId="screen-manuals-add"
        actions={
          <>
            <Button variant="neutral" onClick={() => void navigate(manualsPaths.list)}>
              {WORDS.backToManuals}
            </Button>
            {r.status === "error" ? (
              <Button variant="neutral" disabled={busy} onClick={() => void tryAgain()}>
                {WORDS.tryAgain}
              </Button>
            ) : null}
            <Button variant="main" onClick={() => void navigate(manualsPaths.manual(done.id))}>
              {WORDS.openManual}
            </Button>
          </>
        }
      >
        <div data-testid="manuals-add-result" data-status={r.status}>
          {r.status === "ready" ? (
            <FormMessage>{WORDS.ready}</FormMessage>
          ) : r.status === "processing" ? (
            <FormMessage>{WORDS.processing}</FormMessage>
          ) : r.status === "failed" ? (
            <ErrorBox error={makeError(r.message, "MANUALS-READ-FAILED", SCREEN, business)} />
          ) : (
            <ErrorBox error={makeError(r.message, "MANUALS-READ-ERROR", SCREEN, business)} />
          )}
        </div>
      </FormPage>
    );
  }

  return (
    <FormPage
      title={WORDS.addTitle}
      testId="screen-manuals-add"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(manualsPaths.list)}>
            {WORDS.cancel}
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy || !online}>
            {busy ? WORDS.adding : WORDS.addButton}
          </Button>
        </>
      }
    >
      {!online ? <FormMessage>{MESSAGES.offline}</FormMessage> : null}
      {saveError ? <ErrorBox error={makeError(saveError, "MANUALS-ADD", SCREEN, business)} /> : null}
      <Field
        id="manual-title"
        label={WORDS.titleLabel}
        required
        value={title}
        error={problems.title}
        onChange={(e) => setTitle(e.target.value)}
        onBlur={() => setProblems((p) => ({ ...p, title: checkTitle(title) }))}
      />
      <Field
        id="manual-make"
        label={WORDS.makeLabel}
        value={make}
        error={problems.make}
        onChange={(e) => setMake(e.target.value)}
        onBlur={() => setProblems((p) => ({ ...p, make: checkMakeModel(make) }))}
      />
      <Field
        id="manual-model"
        label={WORDS.modelLabel}
        value={model}
        error={problems.model}
        onChange={(e) => setModel(e.target.value)}
        onBlur={() => setProblems((p) => ({ ...p, model: checkMakeModel(model) }))}
      />
      <div className="flex flex-col gap-2">
        <Label htmlFor="manual-file">{WORDS.fileLabel}</Label>
        <input
          id="manual-file"
          type="file"
          accept="application/pdf,.pdf"
          required
          aria-invalid={problems.file ? true : undefined}
          aria-describedby="manual-file-note"
          className="text-body text-text"
          onChange={(e) => {
            const f = e.target.files?.[0] ?? null;
            setFile(f);
            setProblems((p) => ({ ...p, file: f ? checkFile(f) : null }));
          }}
        />
        <p id="manual-file-note" className={problems.file ? "m-0 text-note text-danger-text" : "m-0 text-note text-text-muted"}>
          {problems.file ?? WORDS.fileHint}
        </p>
      </div>
    </FormPage>
  );
}
