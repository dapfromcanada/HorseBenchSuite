import { useState } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { useFrame } from "@/components/app/AppFrame";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { readImportFile, TEMPLATES, type ImportKind } from "./csv";
import { db, useBusiness, useCanChange, useCantChangeWords } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";

const SCREEN = "Import customers";

/** One row of customers_import() / customers_import_equipment(). */
type Checked = { line: number; customer: string; site: string; equipment?: string; problems: string[] };

type Stage =
  | { step: "choose" }
  | { step: "preview"; fileName: string; rows: Record<string, string | number>[]; checked: Checked[] }
  | { step: "done"; count: number; customers: number };

const KINDS: ReadonlyArray<{ value: ImportKind; label: string }> = [
  { value: "customers", label: "Customers and their sites" },
  { value: "equipment", label: "Equipment at sites already added" },
];

/** Hands the person a file to save, made here in the browser (no server). */
function download(kind: ImportKind) {
  const t = TEMPLATES[kind];
  const url = URL.createObjectURL(new Blob([t.text], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = t.fileName;
  a.click();
  URL.revokeObjectURL(url);
}

/**
 * Import customers (SPEC "Screens"; docs/CONTRACTS.md §9). Form, then a preview list.
 * 1. Choose what the file holds; "Download template" gives the CSV to fill in.
 * 2. Choose the file: it is read here, then every row is checked by the database with nothing
 *    saved (customers_import(rows, false)). The preview lists every row with its problems.
 * 3. "Import N customers" appears only when no row has a problem. It sends the same rows with
 *    save = true; the database checks them all again and saves all or nothing.
 */
export function ImportCustomers() {
  const canChange = useCanChange();
  const cantChange = useCantChangeWords();
  const business = useBusiness();
  const navigate = useNavigate();
  const { layout } = useFrame();
  const [kind, setKind] = useState<ImportKind>("customers");
  const [stage, setStage] = useState<Stage>({ step: "choose" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  if (!canChange) {
    return (
      <FormPage title={SCREEN} testId="screen-import">
        <FormMessage>{cantChange}</FormMessage>
      </FormPage>
    );
  }

  const check = async (rows: Record<string, string | number>[], save: boolean): Promise<Checked[] | null> => {
    const fn = kind === "customers" ? "customers_import" : "customers_import_equipment";
    const { data, error: e } = await db().rpc(fn, { rows, save });
    if (e) {
      // The file-level refusals (empty, too long, who may import) are the database's own words.
      setError(makeError(e.message || "We couldn't check the file. Try again.", `CUST-IMPORT-${e.code ?? "FAILED"}`, SCREEN, business));
      return null;
    }
    return (data ?? []) as Checked[];
  };

  const readFile = async (file: File) => {
    setError(null);
    setStage({ step: "choose" });
    const text = await file.text();
    const read = readImportFile(kind, text);
    if (!read.ok) {
      setError(makeError(read.problem, "CUST-IMPORT-FILE", SCREEN, business));
      return;
    }
    setBusy(true);
    try {
      const checked = await check(read.rows, false);
      if (checked) setStage({ step: "preview", fileName: file.name, rows: read.rows, checked });
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "CUST-IMPORT-NETWORK", SCREEN, business));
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
        // Something changed since the preview (e.g. someone added one of these customers).
        setStage({ ...stage, checked });
        setError(makeError("Nothing was imported: some rows have problems now. Fix them and try again.", "CUST-IMPORT-CHANGED", SCREEN, business));
        return;
      }
      setStage({ step: "done", count: checked.length, customers: new Set(checked.map((r) => r.customer.toLowerCase())).size });
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "CUST-IMPORT-NETWORK", SCREEN, business));
    } finally {
      setBusy(false);
    }
  };

  if (stage.step === "done") {
    return (
      <FormPage
        title={SCREEN}
        testId="screen-import"
        actions={
          <Button variant="main" onClick={() => void navigate(paths.customers())}>
            Show customers
          </Button>
        }
      >
        <FormMessage>
          {kind === "customers"
            ? `Imported ${stage.customers} customer${stage.customers === 1 ? "" : "s"} with ${stage.count} site${stage.count === 1 ? "" : "s"}.`
            : `Imported ${stage.count} machine${stage.count === 1 ? "" : "s"}.`}
        </FormMessage>
      </FormPage>
    );
  }

  const preview = stage.step === "preview" ? stage.checked : [];
  const bad = preview.filter((r) => r.problems.length).length;
  const unit = kind === "customers" ? new Set(preview.map((r) => r.customer.toLowerCase())).size : preview.length;
  const word = kind === "customers" ? (unit === 1 ? "customer" : "customers") : unit === 1 ? "machine" : "machines";
  const ready = stage.step === "preview" && bad === 0;
  const thing = (r: Checked) => (kind === "customers" ? `${r.customer} · ${r.site}` : `${r.equipment ?? ""} · ${r.customer} · ${r.site}`);
  const status = (r: Checked) =>
    r.problems.length ? <StatusBadge tone="todo" label="Fix" /> : <StatusBadge tone="done" label="Ready" />;

  return (
    <FormPage
      title={SCREEN}
      testId="screen-import"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.customers())} disabled={busy}>
            Cancel
          </Button>
          {ready ? (
            <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
              {busy ? "Importing…" : `Import ${unit} ${word}`}
            </Button>
          ) : null}
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <SelectField
        id="import-kind"
        label="What the file holds"
        placeholder="Choose what the file holds"
        options={KINDS}
        value={kind}
        onChange={(e) => {
          setKind((e.target.value || "customers") as ImportKind);
          setStage({ step: "choose" });
          setError(null);
        }}
      />
      <Note>
        {kind === "customers"
          ? "One row per site. A customer with two sites has two rows; the second can leave the contact, phone, email and notes empty."
          : "One row per machine, at a customer and site that are already added."}
      </Note>
      <div>
        <Button variant="neutral" onClick={() => download(kind)}>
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
                      <span>{thing(r)}</span>
                      {r.problems.map((p) => (
                        <span key={p} className="block text-danger-text">
                          {p}
                        </span>
                      ))}
                    </>
                  }
                />
              ))}
            </ListCards>
          ) : (
            <ListTable head={["Line", "Status", kind === "customers" ? "Customer · site" : "Equipment · customer · site", "Problems"]}>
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
