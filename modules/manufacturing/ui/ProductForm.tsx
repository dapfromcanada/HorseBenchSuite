import { useCallback, useState } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, loadPlanning, saveError, useAskBeforeLeaving, useCanPlan, useLoad, useMe } from "./data";
import { paths } from "./paths";
import { MESSAGES } from "./rules";
import { NotReady } from "./shared";

/**
 * Add product (Form): pick a part from Parts that this shop makes (one not already a product,
 * not archived), and notes. Planners only; others read the database's sentence.
 */
export function ProductForm() {
  const navigate = useNavigate();
  const canPlan = useCanPlan();
  const { business } = useMe();
  const load = useCallback(async () => {
    const p = await loadPlanning();
    const taken = new Set(p.products.map((x) => x.part_id));
    return p.parts.filter((x) => !x.archived && !taken.has(x.id));
  }, []);
  const { state, reload } = useLoad(load, "MFG-PRODUCT-NEW", "Add product", "We couldn't find the parts.");
  const [partId, setPartId] = useState("");
  const [notes, setNotes] = useState("");
  const [partError, setPartError] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const [saving, setSaving] = useState(false);
  useAskBeforeLeaving(!!partId || !!notes.trim());

  const save = async () => {
    if (saving) return;
    if (!partId) {
      setPartError("Choose the part this shop makes.");
      return;
    }
    setSaving(true);
    setError(null);
    const { data, error: e } = await db()
      .from("mfg_products")
      .insert({ part_id: partId, notes: notes.trim() || null })
      .select("id")
      .single();
    setSaving(false);
    if (e || !data) {
      setError(saveError(e, "product", "MFG-PRODUCT-SAVE", "Add product", business));
      return;
    }
    void navigate(paths.product((data as { id: string }).id));
  };

  const actions = (
    <>
      <Button onClick={() => void navigate(paths.products)}>Cancel</Button>
      <Button variant="main" type="submit" form={FORM_ID} disabled={saving || state.status !== "ready"}>
        {saving ? "Saving…" : "Save product"}
      </Button>
    </>
  );

  return (
    <FormPage title="Add product" testId="screen-mfg-product-new" actions={actions} onSubmit={() => void save()}>
      {!canPlan ? <p className="m-0 text-body text-text-muted">{MESSAGES.planner}</p> : null}
      {state.status !== "ready" ? (
        <NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} />
      ) : (
        <>
          <SelectField
            id="mfg-product-part"
            label="Part made here (required)"
            placeholder={state.data.length ? "Choose a part" : "No parts left to choose: add the part in Parts first"}
            options={state.data.map((p) => ({ value: p.id, label: `${p.part_number} · ${p.name}` }))}
            value={partId}
            error={partError}
            onChange={(e) => {
              setPartId(e.target.value);
              setPartError(null);
            }}
          />
          <Field id="mfg-product-notes" label="Notes" value={notes} onChange={(e) => setNotes(e.target.value)} />
        </>
      )}
      {error ? <ErrorBox error={error} /> : null}
    </FormPage>
  );
}
