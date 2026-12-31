import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { parseCsv } from "@modules/customers/ui/csv";
import { useFrame } from "@/components/app/AppFrame";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadSeesCost, useMe } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { IMPORT_TEMPLATE, importCostNote, MESSAGES, readPartsFile, SCREEN_WORDS, OneAtATime } from "./rules";

const SCREEN = "Import parts";

/** One row of inventory_import(). */
type Checked = { line: number; part_number: string; name: string; problems: string[] };

type Stage =
  | { step: "choose" }
  | { step: "preview"; fileName: string; rows: Record<string, string | number>[]; checked: Checked[] }
  | { step: "done"; count: number; costNote: string | null };

/** Hands the person the template, made here in the browser (no server). */
function download() {
  const url = URL.createObjectURL(new Blob([IMPORT_TEMPLATE.text], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = IMPORT_TEMPLATE.fileName;
  a.click();
  URL.revokeObjectURL(url);
}

/**
 * Import parts (SPEC "Setup step": parts by hand, or an import with preview, all or nothing;
 * docs/CONTRACTS.md §9), at /m/inventory/import. Built as customers' Import customers is:
 * 1. "Download template" gives the CSV to fill in (one row per part; On hand and Location optional).
 * 2. Choose the file: it is read here (customers' CSV reader), then every row is checked by the
 *    database with nothing saved (inventory_import(rows, false)). The preview lists every row with
 *    its problems, in the database's words.
 * 3. "Import N parts" appears only when no row has a problem. It sends the same rows with
 *    save = true; the database checks them all again and saves all or nothing.
 * Someone whose "See part cost" is Off has the Cost column ignored by the database (explore2 #2);
 * the preview and the result say "Costs were left out because you can't see part cost."
 */
export function ImportParts() {
  const me = useMe();
  const navigate = useNavigate();
  const { layout } = useFrame();
  const [stage, setStage] = useState<Stage>({ step: "choose" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  // One save at a time: a second click in the same instant does nothing (click-through E8).
  // Above the early return: a hook must run on every render.
  const gate = useRef(new OneAtATime());
  // Until the answer comes, assume cost is seen (no note); the database decides either way.
  const [seesCost, setSeesCost] = useState(true);
  useEffect(() => {
    let live = true;
    loadSeesCost().then((s) => live && setSeesCost(s), () => undefined);
    return () => {
      live = false;
    };
  }, []);

  if (!me.canChange) {
    return (
      <FormPage title={SCREEN} testId="screen-parts-import">
        <FormMessage>{MESSAGES.officeOnly}</FormMessage>
      </FormPage>
    );
  }

  const check = async (rows: Record<string, string | number>[], save: boolean): Promise<Checked[] | null> => {
    const { data, error: e } = await db().rpc("inventory_import", { rows, save });
    if (e) {
      // The file-level refusals (empty, too long, who may import) are the database's own words.
      setError(makeError(e.message || "We couldn't check the file. Try again.", `PARTS-IMPORT-${e.code ?? "FAILED"}`, SCREEN, me.business));
      return null;
    }
    return (data ?? []) as Checked[];
  };

  const readFile = async (file: File) => {
    setError(null);
    setStage({ step: "choose" });
    const read = readPartsFile(parseCsv(await file.text()));
    if (!read.ok) {
      setError(makeError(read.problem, "PARTS-IMPORT-FILE", SCREEN, me.business));
      return;
    }
    setBusy(true);
    try {
      const checked = await check(read.rows, false);
      if (checked) setStage({ step: "preview", fileName: file.name, rows: read.rows, checked });
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PARTS-IMPORT-NETWORK", SCREEN, me.business));
    } finally {
      setBusy(false);
    }
  };

  const save = async () => {
    if (stage.step !== "preview" || busy) return;
    setError(null);
    setBusy(true);
    try {
      const checked = await check(stage.rows, true);
      if (!checked) return;
      if (checked.some((r) => r.problems.length)) {
        // Something changed since the preview (e.g. someone added one of these parts).
        setStage({ ...stage, checked });
        setError(makeError("Nothing was imported: some rows have problems now. Fix them and try again.", "PARTS-IMPORT-CHANGED", SCREEN, me.business));
        return;
      }
      setStage({ step: "done", count: checked.length, costNote: importCostNote(seesCost, stage.rows) });
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PARTS-IMPORT-NETWORK", SCREEN, me.business));
    } finally {
      setBusy(false);
    }
  };

  if (stage.step === "done") {
    return (
      <FormPage
        title={SCREEN}
        testId="screen-parts-import"
        actions={
          <Button variant="main" onClick={() => void navigate(paths.parts)}>
            Show parts
          </Button>
        }
      >
        <FormMessage>{`Imported ${stage.count} part${stage.count === 1 ? "" : "s"}.`}</FormMessage>
        {stage.costNote ? <Note testId="import-cost-note">{stage.costNote}</Note> : null}
      </FormPage>
    );
  }

  const preview = stage.step === "preview" ? stage.checked : [];
  const bad = preview.filter((r) => r.problems.length).length;
  const ready = stage.step === "preview" && bad === 0;
  const thing = (r: Checked) => [r.part_number, r.name].filter(Boolean).join(" · ");
  const status = (r: Checked) => (r.problems.length ? <StatusBadge tone="todo" label="Fix" /> : <StatusBadge tone="done" label="Ready" />);

  return (
    <FormPage
      title={SCREEN}
      testId="screen-parts-import"
      onSubmit={() => void gate.current.run(save)}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.parts)} disabled={busy}>
            Cancel
          </Button>
          {ready ? (
            <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
              {busy ? "Importing…" : `Import ${preview.length} part${preview.length === 1 ? "" : "s"}`}
            </Button>
          ) : null}
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Note>{SCREEN_WORDS.importHow}</Note>
      <div>
        <Button variant="neutral" onClick={download}>
          Download template
        </Button>
      </div>
      <div className="flex flex-col gap-2">
        <Label htmlFor="import-file">CSV file</Label>
        <Input
          id="import-file"
          type="file"
          accept=".csv,text/csv"
          disabled={busy}
          onChange={(e) => {
            const file = e.target.files?.[0];
            if (file) void readFile(file);
            e.target.value = "";
          }}
        />
      </div>
      {busy && stage.step === "choose" ? <FormMessage>Checking the file…</FormMessage> : null}
      {stage.step === "preview" ? (
        <div className="flex flex-col gap-4" data-testid="import-preview">
          <FormMessage>
            {bad === 0
              ? `${stage.fileName}: ${preview.length} row${preview.length === 1 ? "" : "s"}, no problems. Nothing is saved until you import.`
              : `${stage.fileName}: ${bad} of ${preview.length} rows ${bad === 1 ? "has" : "have"} problems. Nothing is imported until every row is fixed. Fix the file and choose it again.`}
          </FormMessage>
          {importCostNote(seesCost, stage.rows) ? <Note testId="import-cost-note">{importCostNote(seesCost, stage.rows)}</Note> : null}
          {layout === "touch" ? (
            <ListCards>
              {preview.map((r) => (
                <ListCard
                  key={r.line}
                  testId="import-row"
                  title={`Line ${r.line}`}
                  badge={status(r)}
                  facts={
                    <>
                      <div>{thing(r)}</div>
                      {r.problems.map((p) => (
                        <div key={p} className="text-danger-text">
                          {p}
                        </div>
                      ))}
                    </>
                  }
                />
              ))}
            </ListCards>
          ) : (
            <ListTable head={["Line", "Status", "Part number · name", "Problems"]}>
              {preview.map((r) => (
                <tr key={r.line} data-testid="import-row">
                  <ListCell className="text-right">{r.line}</ListCell>
                  <ListCell>{status(r)}</ListCell>
                  <ListCell>{thing(r)}</ListCell>
                  <ListCell className="text-danger-text">{r.problems.join(" ")}</ListCell>
                </tr>
              ))}
            </ListTable>
          )}
        </div>
      ) : null}
    </FormPage>
  );
}
