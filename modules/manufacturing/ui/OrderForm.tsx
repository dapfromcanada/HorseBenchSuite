import { useCallback, useState } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, loadOpenJobs, loadPlanning, saveError, useAskBeforeLeaving, useLoad, useMe } from "./data";
import { paths } from "./paths";
import { qtyProblem } from "./rules";
import { NotReady } from "./shared";

const SCREEN = "New production order";

/** New production order (Form): product, quantity, due date, optional job. Opens as Planned. */
export function OrderForm() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const { business } = useMe();
  const load = useCallback(async () => {
    const [p, jobs] = await Promise.all([loadPlanning(), loadOpenJobs()]);
    const part = new Map(p.parts.map((x) => [x.id, x]));
    const products = p.products
      .filter((x) => !x.archived_at)
      .map((x) => ({ id: x.id, label: `${part.get(x.part_id)?.part_number ?? ""} · ${part.get(x.part_id)?.name ?? ""}` }))
      .sort((a, b) => a.label.localeCompare(b.label));
    return { products, jobs };
  }, []);
  const { state, reload } = useLoad(load, "MFG-ORDER-NEW", SCREEN, "We couldn't find the products.");
  const [productId, setProductId] = useState(params.get("product") ?? "");
  const [qty, setQty] = useState("1");
  const [due, setDue] = useState("");
  const [jobId, setJobId] = useState("");
  const [errs, setErrs] = useState<{ product?: string | null; qty?: string | null }>({});
  const [error, setError] = useState<AppError | null>(null);
  const [saving, setSaving] = useState(false);
  useAskBeforeLeaving(qty !== "1" || !!due || !!jobId);

  const save = async () => {
    if (saving) return;
    const e = { product: productId ? null : "Choose the product to make.", qty: qtyProblem(qty) };
    setErrs(e);
    if (e.product || e.qty) return;
    setSaving(true);
    setError(null);
    const { data, error: err } = await db()
      .from("mfg_orders")
      .insert({ product_id: productId, qty: Number(qty), due_on: due || null, job_id: jobId || null })
      .select("id")
      .single();
    setSaving(false);
    if (err || !data) return setError(saveError(err, "order", "MFG-ORDER-SAVE", SCREEN, business));
    void navigate(paths.order((data as { id: string }).id));
  };

  const actions = (
    <>
      <Button onClick={() => void navigate(productId ? paths.product(productId) : paths.orders)}>Cancel</Button>
      <Button variant="main" type="submit" form={FORM_ID} disabled={saving || state.status !== "ready"}>
        {saving ? "Saving…" : "Save order"}
      </Button>
    </>
  );

  return (
    <FormPage title={SCREEN} testId="screen-mfg-order-new" actions={actions} onSubmit={() => void save()}>
      {state.status !== "ready" ? (
        <NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} />
      ) : (
        <>
          <SelectField
            id="mfg-order-product"
            label="Product (required)"
            placeholder="Choose a product"
            options={state.data.products.map((p) => ({ value: p.id, label: p.label }))}
            value={productId}
            error={errs.product}
            onChange={(e) => setProductId(e.target.value)}
          />
          <Field id="mfg-order-qty" label="Quantity (required)" inputMode="decimal" value={qty} error={errs.qty} onChange={(e) => setQty(e.target.value)} onBlur={() => setErrs({ ...errs, qty: qtyProblem(qty) })} />
          <Field id="mfg-order-due" label="Due" type="date" value={due} onChange={(e) => setDue(e.target.value)} />
          <SelectField
            id="mfg-order-job"
            label="Job"
            placeholder="No job"
            options={state.data.jobs.map((j) => ({ value: j.id, label: `Job ${j.number}` }))}
            value={jobId}
            onChange={(e) => setJobId(e.target.value)}
          />
        </>
      )}
      {error ? <ErrorBox error={error} /> : null}
    </FormPage>
  );
}
