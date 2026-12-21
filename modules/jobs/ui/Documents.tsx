import { useState } from "react";
import { useFrame } from "@/components/app/AppFrame";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Label } from "@/components/ui/label";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { documentsFor, OfflineError, openDocument, useOffline, type OfflineDocument } from "@/lib/offline";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  addDocument,
  dateWords,
  DOCUMENT_KINDS,
  DOCUMENT_MAX_BYTES,
  documentExtension,
  documentKindLabel,
  documentLink,
  saveError,
  useBusiness,
  type DocumentKind,
  type DocumentRow,
} from "./data";
import { Note } from "./parts";
import { DOCUMENT_WORDS, PLAN_WORDS } from "./rules";

/**
 * Slice 5.4: a work order's documents (instructions, drawings, sign-off sheets, vendor quotes,
 * permit copies; PDF, JPG or PNG, up to 20 MB), with the whole job's documents. "Open" asks the
 * storage server for a short-lived link (a tech reads only work orders they're on). "Add document"
 * ('jobs') puts the file in the business's own folder for the job, then saves its row.
 */
export function DocumentsTab({
  jobId,
  workOrderId,
  documents,
  canAdd,
  title,
  onAdded,
}: {
  jobId: string;
  workOrderId: string;
  documents: DocumentRow[];
  canAdd: boolean;
  title: string;
  onAdded: () => void;
}) {
  const { layout } = useFrame();
  const business = useBusiness();
  const [adding, setAdding] = useState(false);
  const [kind, setKind] = useState<DocumentKind | "">("");
  const [file, setFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const open = async (d: DocumentRow) => {
    setError(null);
    const link = await documentLink(d.storage_path).catch(() => null);
    if (link) window.open(link, "_blank", "noopener");
    else setError(makeError(CANT_REACH_MESSAGE, "DOCUMENT-OPEN", title, business));
  };

  const add = async () => {
    if (busy) return;
    setError(null);
    const problems: string[] = [];
    if (!kind) problems.push(PLAN_WORDS.documentKind);
    if (!file) problems.push(DOCUMENT_WORDS.pickFile);
    else if (!documentExtension(file) || file.size > DOCUMENT_MAX_BYTES) problems.push(PLAN_WORDS.documentFile);
    if (problems.length || !file || !kind) {
      setError(makeError(`Fix these, then add again: ${problems.join(" ")}`, "DOCUMENT-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      await addDocument({ jobId, workOrderId, kind, file });
      setAdding(false);
      setKind("");
      setFile(null);
      onAdded();
    } catch (e) {
      const m = e as { message?: string; code?: string } | null;
      setError(m?.message ? saveError({ message: m.message, code: m.code }, "document", "DOCUMENT-ADD", title, business) : makeError(CANT_REACH_MESSAGE, "DOCUMENT-ADD-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  const scope = (d: DocumentRow) => (d.work_order_id ? "This work order" : "Whole job");
  const openButton = (d: DocumentRow) => (
    <Button variant="neutral" onClick={() => void open(d)}>
      Open
    </Button>
  );

  return (
    <div className="flex flex-col gap-4" data-testid="work-order-documents">
      {error ? <ErrorBox error={error} /> : null}
      {canAdd && !adding ? (
        <div className="flex justify-end">
          <Button variant="main" onClick={() => setAdding(true)}>
            Add document
          </Button>
        </div>
      ) : null}
      {adding ? (
        <div className="flex flex-col gap-3 rounded-card border border-border bg-surface p-4" data-testid="document-form">
          <SelectField
            id="document-kind"
            label="What it is"
            placeholder="Choose what it is"
            options={DOCUMENT_KINDS.map((k) => ({ value: k.id, label: k.label }))}
            value={kind}
            onChange={(e) => setKind(e.target.value as DocumentKind | "")}
          />
          <div className="flex flex-col gap-2">
            <Label htmlFor="document-file">File</Label>
            <input
              id="document-file"
              type="file"
              accept="application/pdf,image/jpeg,image/png,.pdf,.jpg,.jpeg,.png"
              className="text-body text-text"
              onChange={(e) => setFile(e.target.files?.[0] ?? null)}
            />
            <p className="m-0 text-note text-text-muted">PDF, JPG or PNG, up to 20 MB.</p>
          </div>
          <div className="flex flex-wrap justify-end gap-3">
            <Button variant="neutral" disabled={busy} onClick={() => setAdding(false)}>
              Cancel
            </Button>
            <Button variant="main" disabled={busy} onClick={() => void add()}>
              {busy ? "Adding…" : "Add document"}
            </Button>
          </div>
        </div>
      ) : null}
      {documents.length === 0 ? (
        <p className="m-0 text-body text-muted">No documents yet.</p>
      ) : layout === "touch" ? (
        <ListCards>
          {documents.map((d) => (
            <ListCard
              key={d.id}
              testId="document-row"
              title={d.file_name}
              facts={
                <>
                  {documentKindLabel(d.kind)}. {scope(d)}. Added {dateWords(d.uploaded_at.slice(0, 10))}.
                </>
              }
              actions={openButton(d)}
            />
          ))}
        </ListCards>
      ) : (
        <ListTable head={["File", "What it is", "For", "Added", ""]}>
          {documents.map((d) => (
            <tr key={d.id} data-testid="document-row">
              <ListCell>{d.file_name}</ListCell>
              <ListCell>{documentKindLabel(d.kind)}</ListCell>
              <ListCell>{scope(d)}</ListCell>
              <ListCell>{dateWords(d.uploaded_at.slice(0, 10))}</ListCell>
              <ListCell>{openButton(d)}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );
}

/** Slice 5.4: one document in a tablet packet (jobs_check_out_work_order's "documents"). */
export type PacketDocument = { id: string; kind: string; file_name: string; storage_path: string; work_order_id: string | null };

/**
 * The tablet's Documents tab: the work order's documents and the whole job's, from the packet,
 * through shell's offline store. Each file is kept on the tablet at take-out (and retried on each
 * sync), so "Open" works with no signal once it says "On tablet". One not kept yet is fetched with
 * signal; with no signal the store answers with our sentence (DOCUMENT_WORDS.noSignal).
 */
export function TabletDocuments({ checkoutId }: { checkoutId: string }) {
  useOffline(); // shows "On tablet" as each file arrives
  const documents = documentsFor(checkoutId);
  const [problem, setProblem] = useState<string | null>(null);
  const open = async (d: OfflineDocument) => {
    setProblem(null);
    try {
      window.open(await openDocument(checkoutId, d.id), "_blank");
    } catch (e) {
      setProblem(e instanceof OfflineError ? e.message : DOCUMENT_WORDS.noSignal);
    }
  };
  if (!documents.length) return <p className="m-0 text-body text-muted">No documents for this work order.</p>;
  return (
    <div className="flex flex-col gap-4" data-testid="tablet-documents">
      {problem ? <Note testId="tablet-document-problem">{problem}</Note> : null}
      <ListCards>
        {documents.map((d) => (
          <ListCard
            key={d.id}
            testId="tablet-document"
            title={d.file_name}
            facts={
              <>
                {documentKindLabel(d.kind)}. {d.work_order_id ? "This work order" : "Whole job"}.
                {d.onTablet ? <span data-testid="tablet-document-kept"> {DOCUMENT_WORDS.onTablet}.</span> : null}
              </>
            }
            actions={
              <Button variant="neutral" onClick={() => void open(d)}>
                Open
              </Button>
            }
          />
        ))}
      </ListCards>
    </div>
  );
}