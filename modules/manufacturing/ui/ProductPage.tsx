import { useCallback, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCell } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, loadCertKinds, loadPlanning, saveError, useCanPlan, useLoad, useMe, type Step } from "./data";
import { paths } from "./paths";
import { billRows, dateWords, minutesProblem, moveStep, qtyProblem, qtyWords, stepNameProblem } from "./rules";
import { Note, NotReady, OrderBadge, Th } from "./shared";

const SCREEN = "Product";
/** Indent for each level of a bill (level 1 none). */
const INDENT = ["", "pl-4", "pl-8", "pl-12", "pl-12"];

/**
 * Product (Detail page): the bill (add, change, remove lines; made sub-assemblies opened under
 * their line, with their level), the routing (add, move up or down, remove steps), the product's
 * orders, New order. Planners change things; everyone in the business reads.
 */
export function ProductPage() {
  const { productId = "" } = useParams();
  const navigate = useNavigate();
  const canPlan = useCanPlan();
  const { business } = useMe();
  const load = useCallback(async () => {
    const [p, kinds] = await Promise.all([loadPlanning(), loadCertKinds()]);
    return p.products.some((x) => x.id === productId) ? { ...p, kinds } : null;
  }, [productId]);
  const { state, reload, refresh } = useLoad(load, "MFG-PRODUCT", SCREEN, "We couldn't find that product.");
  const [error, setError] = useState<AppError | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirmArchive, setConfirmArchive] = useState(false);
  // add-a-line and add-a-step fields
  const [linePart, setLinePart] = useState("");
  const [lineQty, setLineQty] = useState("1");
  const [lineErr, setLineErr] = useState<string | null>(null);
  const [edits, setEdits] = useState<Record<string, string>>({});
  const [stepName, setStepName] = useState("");
  const [stepSetup, setStepSetup] = useState("0");
  const [stepRun, setStepRun] = useState("0");
  const [stepCert, setStepCert] = useState("");
  const [stepErr, setStepErr] = useState<{ name?: string | null; setup?: string | null; run?: string | null }>({});

  if (state.status !== "ready") {
    return (
      <DetailPage
        title={SCREEN}
        facts={[]}
        tabs={[{ id: "bill", label: "Bill", content: <NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} /> }]}
      />
    );
  }

  const { products, lines, steps, parts, orders, kinds } = state.data;
  const product = products.find((p) => p.id === productId)!;
  const part = new Map(parts.map((p) => [p.id, p]));
  const me = part.get(product.part_id);
  const title = me ? `${me.part_number} · ${me.name}` : SCREEN;
  const rows = billRows(product.id, products, lines);
  const mySteps = steps.filter((s) => s.product_id === product.id).sort((a, b) => a.position - b.position);
  const myOrders = orders.filter((o) => o.product_id === product.id);
  const kindName = new Map(kinds.map((k) => [k.id, k.name]));
  const archived = !!product.archived_at;

  // One save at a time; a refusal shows the database's sentence.
  const run = async (what: string, code: string, f: () => PromiseLike<{ error: { message: string; code?: string } | null }>) => {
    if (busy) return false;
    setBusy(true);
    setError(null);
    const { error: e } = await f();
    setBusy(false);
    if (e) {
      setError(saveError(e, what, code, SCREEN, business));
      return false;
    }
    await refresh();
    return true;
  };

  const addLine = async () => {
    const q = qtyProblem(lineQty);
    if (!linePart) return setLineErr("Choose a part.");
    if (q) return setLineErr(q);
    setLineErr(null);
    if (await run("part", "MFG-BOM-ADD", () => db().from("mfg_bom_lines").insert({ product_id: product.id, part_id: linePart, qty: Number(lineQty) }))) {
      setLinePart("");
      setLineQty("1");
    }
  };
  const saveQty = async (id: string) => {
    const v = edits[id] ?? "";
    const q = qtyProblem(v);
    if (q) return setError(saveError({ message: q }, "part", "MFG-BOM-QTY", SCREEN, business));
    if (await run("part", "MFG-BOM-QTY", () => db().from("mfg_bom_lines").update({ qty: Number(v) }).eq("id", id)))
      setEdits((all) => Object.fromEntries(Object.entries(all).filter(([k]) => k !== id)));
  };
  const removeLine = (id: string) => void run("part", "MFG-BOM-REMOVE", () => db().from("mfg_bom_lines").delete().eq("id", id));

  const addStep = async () => {
    const e = { name: stepNameProblem(stepName), setup: minutesProblem(stepSetup, true), run: minutesProblem(stepRun, false) };
    setStepErr(e);
    if (e.name || e.setup || e.run) return;
    if (
      await run("step", "MFG-STEP-ADD", () =>
        db()
          .from("mfg_routing_steps")
          .insert({ product_id: product.id, name: stepName.trim(), setup_minutes: Number(stepSetup), run_minutes_each: Number(stepRun), cert_type_id: stepCert || null }),
      )
    ) {
      setStepName("");
      setStepSetup("0");
      setStepRun("0");
      setStepCert("");
    }
  };
  const move = async (s: Step, dir: -1 | 1) => {
    const pair = moveStep(mySteps, s.id, dir);
    if (!pair) return;
    await run("step", "MFG-STEP-MOVE", async () => {
      for (const x of pair) {
        const r = await db().from("mfg_routing_steps").update({ position: x.position }).eq("id", x.id);
        if (r.error) return r;
      }
      return { error: null };
    });
  };
  const removeStep = (id: string) => void run("step", "MFG-STEP-REMOVE", () => db().from("mfg_routing_steps").delete().eq("id", id));

  const archive = async () => {
    if (await run("product", "MFG-PRODUCT-ARCHIVE", () => db().from("mfg_products").update({ archived_at: archived ? null : new Date().toISOString() }).eq("id", product.id)))
      setConfirmArchive(false);
  };

  const choosable = parts.filter((p) => !p.archived && p.id !== product.part_id);

  const bill = (
    <div className="flex flex-col gap-4" data-testid="mfg-bill">
      {rows.length === 0 ? <Note testId="mfg-bill-empty">No parts yet. Add the parts this product is made of.</Note> : null}
      {rows.length ? (
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              <Th right>Level</Th>
              <Th>Part number</Th>
              <Th>Name</Th>
              <Th right>Qty for one</Th>
              {canPlan ? <Th>Change</Th> : null}
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => {
              const p = part.get(r.line.part_id);
              const top = r.level === 1;
              return (
                <tr key={`${r.line.id}-${r.level}`} data-testid="mfg-bill-row">
                  <ListCell className="text-right">{r.level}</ListCell>
                  <ListCell>
                    <span className={INDENT[r.level - 1] ?? ""}>{p?.part_number ?? ""}</span>
                    {r.made ? " (made here)" : ""}
                  </ListCell>
                  <ListCell>{p?.name ?? ""}</ListCell>
                  <ListCell className="text-right">{qtyWords(r.perOne, p?.unit)}</ListCell>
                  {canPlan ? (
                    <ListCell>
                      {top && !archived ? (
                        <div className="flex flex-wrap items-end gap-2">
                          <Field
                            id={`mfg-qty-${r.line.id}`}
                            label={`Qty of ${p?.part_number ?? "part"}`}
                            inputMode="decimal"
                            value={edits[r.line.id] ?? String(r.line.qty)}
                            onChange={(e) => setEdits({ ...edits, [r.line.id]: e.target.value })}
                          />
                          <Button disabled={busy || edits[r.line.id] === undefined} onClick={() => void saveQty(r.line.id)}>
                            Save qty
                          </Button>
                          <Button disabled={busy} onClick={() => removeLine(r.line.id)}>
                            Remove part
                          </Button>
                        </div>
                      ) : null}
                    </ListCell>
                  ) : null}
                </tr>
              );
            })}
          </tbody>
        </table>
      ) : null}
      {canPlan && !archived ? (
        <div className="flex flex-wrap items-end gap-4" data-testid="mfg-bill-add">
          <SelectField
            id="mfg-line-part"
            label="Part"
            placeholder="Choose a part"
            options={choosable.map((p) => ({ value: p.id, label: `${p.part_number} · ${p.name}` }))}
            value={linePart}
            error={lineErr}
            onChange={(e) => setLinePart(e.target.value)}
          />
          <Field id="mfg-line-qty" label="Qty for one" inputMode="decimal" value={lineQty} onChange={(e) => setLineQty(e.target.value)} />
          <Button disabled={busy} onClick={() => void addLine()}>
            Add part to bill
          </Button>
        </div>
      ) : null}
    </div>
  );

  const routing = (
    <div className="flex flex-col gap-4" data-testid="mfg-routing">
      {mySteps.length === 0 ? <Note testId="mfg-routing-empty">No steps yet. Add the steps to make this product, in order.</Note> : null}
      {mySteps.length ? (
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              <Th right>Step</Th>
              <Th>Name</Th>
              <Th right>Set-up (min)</Th>
              <Th right>Run each (min)</Th>
              <Th>Certification needed</Th>
              {canPlan ? <Th>Change</Th> : null}
            </tr>
          </thead>
          <tbody>
            {mySteps.map((s, i) => (
              <tr key={s.id} data-testid="mfg-step-row">
                <ListCell className="text-right">{i + 1}</ListCell>
                <ListCell>{s.name}</ListCell>
                <ListCell className="text-right">{s.setup_minutes}</ListCell>
                <ListCell className="text-right">{qtyWords(s.run_minutes_each)}</ListCell>
                <ListCell>{s.cert_type_id ? (kindName.get(s.cert_type_id) ?? "") : "None"}</ListCell>
                {canPlan ? (
                  <ListCell>
                    <div className="flex flex-wrap gap-2">
                      <Button disabled={busy || i === 0} onClick={() => void move(s, -1)}>
                        Move up
                      </Button>
                      <Button disabled={busy || i === mySteps.length - 1} onClick={() => void move(s, 1)}>
                        Move down
                      </Button>
                      <Button disabled={busy} onClick={() => removeStep(s.id)}>
                        Remove step
                      </Button>
                    </div>
                  </ListCell>
                ) : null}
              </tr>
            ))}
          </tbody>
        </table>
      ) : null}
      {canPlan && !archived ? (
        <div className="flex flex-wrap items-end gap-4" data-testid="mfg-routing-add">
          <Field id="mfg-step-name" label="Step name" value={stepName} error={stepErr.name} onChange={(e) => setStepName(e.target.value)} />
          <Field id="mfg-step-setup" label="Set-up (min)" inputMode="numeric" value={stepSetup} error={stepErr.setup} onChange={(e) => setStepSetup(e.target.value)} />
          <Field id="mfg-step-run" label="Run each (min)" inputMode="decimal" value={stepRun} error={stepErr.run} onChange={(e) => setStepRun(e.target.value)} />
          <SelectField
            id="mfg-step-cert"
            label="Certification needed"
            placeholder="None"
            options={kinds.filter((k) => !k.archived).map((k) => ({ value: k.id, label: k.name }))}
            value={stepCert}
            onChange={(e) => setStepCert(e.target.value)}
          />
          <Button disabled={busy} onClick={() => void addStep()}>
            Add step
          </Button>
        </div>
      ) : null}
    </div>
  );

  const ordersTab = myOrders.length ? (
    <table className="w-full border-collapse text-left text-body">
      <thead>
        <tr>
          <Th>Order</Th>
          <Th>Status</Th>
          <Th>Due</Th>
          <Th right>Qty</Th>
        </tr>
      </thead>
      <tbody>
        {myOrders.map((o) => (
          <tr key={o.id} data-testid="mfg-product-order-row">
            <ListCell>
              <Link to={paths.order(o.id)} className="text-text underline underline-offset-4">
                {o.number}
              </Link>
            </ListCell>
            <ListCell>
              <OrderBadge status={o.status} />
            </ListCell>
            <ListCell>{dateWords(o.due_on)}</ListCell>
            <ListCell className="text-right">{qtyWords(o.qty)}</ListCell>
          </tr>
        ))}
      </tbody>
    </table>
  ) : (
    <Note>No orders for this product yet.</Note>
  );

  const actions = canPlan ? (
    <>
      <Button disabled={busy} onClick={() => setConfirmArchive(true)}>
        {archived ? "Bring back product" : "Archive product"}
      </Button>
      {!archived ? (
        <Button variant="main" onClick={() => void navigate(paths.newOrder(product.id))}>
          New order
        </Button>
      ) : null}
    </>
  ) : null;

  return (
    <>
      <DetailPage
        title={title}
        testId="screen-mfg-product"
        badge={archived ? <StatusBadge tone="neutral" label="Archived" /> : rows.length ? <StatusBadge tone="done" label="Ready" /> : <StatusBadge tone="todo" label="No parts yet" />}
        facts={[
          { label: "Part", value: me ? <Link to={paths.part(me.id)} className="text-text underline underline-offset-4">{me.part_number}</Link> : "" },
          { label: "Parts in bill", value: String(lines.filter((l) => l.product_id === product.id).length) },
          { label: "Steps", value: String(mySteps.length) },
          { label: "Notes", value: product.notes ?? "" },
        ]}
        tabs={[
          { id: "bill", label: "Bill of materials", content: <div className="flex flex-col gap-4">{error ? <ErrorBox error={error} /> : null}{bill}</div> },
          { id: "routing", label: "Routing", content: <div className="flex flex-col gap-4">{error ? <ErrorBox error={error} /> : null}{routing}</div> },
          { id: "orders", label: "Orders", content: ordersTab },
        ]}
        actions={actions}
      />
      {confirmArchive ? (
        <ConfirmDialog
          title={archived ? "Bring back this product?" : "Archive this product?"}
          message={archived ? `${title} can get new orders again.` : `${title} gets no new orders. Its bill, steps and orders are kept.`}
          confirmLabel={archived ? "Bring back product" : "Archive product"}
          busyLabel="Saving…"
          busy={busy}
          onConfirm={() => void archive()}
          onCancel={() => setConfirmArchive(false)}
        />
      ) : null}
    </>
  );
}
