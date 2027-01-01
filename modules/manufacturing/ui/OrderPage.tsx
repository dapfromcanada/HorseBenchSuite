import { useCallback, useState } from "react";
import { Link, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCell } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, loadOrder, saveError, useCanPlan, useLoad, useMe } from "./data";
import { paths } from "./paths";
import { dateWords, qtyWords, stepsNotDone } from "./rules";
import { Note, NotReady, OrderBadge, Th, Warnings } from "./shared";

const SCREEN = "Production order";

/**
 * Production order (Detail page): the material check (every plain part for the whole order,
 * in stock, short), the steps with Done buttons and their warnings, Start, Finish, Cancel; a link
 * to the job. Short parts warn on Start; Finish is refused while anything is short (the database
 * says which). Steps not done warn, never block: Finish asks first, naming how many. Anyone in the
 * business marks steps done; planners start, finish and cancel.
 */
export function OrderPage() {
  const { orderId = "" } = useParams();
  const canPlan = useCanPlan();
  const { business } = useMe();
  const load = useCallback(() => loadOrder(orderId), [orderId]);
  const { state, reload, refresh } = useLoad(load, "MFG-ORDER", SCREEN, "We couldn't find that production order.");
  const [error, setError] = useState<AppError | null>(null);
  const [busy, setBusy] = useState(false);
  const [warnings, setWarnings] = useState<string[]>([]);
  const [confirmCancel, setConfirmCancel] = useState(false);
  const [confirmFinish, setConfirmFinish] = useState(false);

  if (state.status !== "ready") {
    return (
      <DetailPage
        title={SCREEN}
        facts={[]}
        tabs={[{ id: "material", label: "Material", content: <NotReady error={state.status === "failed" ? state.error : null} onRetry={() => void reload()} /> }]}
      />
    );
  }
  const { order, check, steps } = state.data;
  const open = order.status === "planned" || order.status === "started";
  const anyShort = check.some((c) => c.short > 0);
  const notDone = order.status === "started" ? stepsNotDone(steps) : null;

  const call = async (code: string, fn: string, args: Record<string, string>, after?: (data: unknown) => void) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    const { data, error: e } = await db().rpc(fn, args);
    setBusy(false);
    if (e) return setError(saveError(e, "order", code, SCREEN, business));
    after?.(data);
    await refresh();
  };
  const start = () => void call("MFG-ORDER-START", "mfg_start_order", { order_id: order.id }, (d) => setWarnings(Array.isArray(d) ? (d as string[]) : []));
  const finish = () =>
    void call("MFG-ORDER-FINISH", "mfg_finish_order", { order_id: order.id }, (d) => {
      setConfirmFinish(false);
      setWarnings(Array.isArray(d) ? (d as string[]) : []);
    });
  // Steps not done: ask first, naming how many (a warning, never a block). With a part short the
  // database refuses anyway, so it says why straight away instead.
  const askFinish = () => (notDone && !anyShort ? setConfirmFinish(true) : finish());
  const cancel = () =>
    void call("MFG-ORDER-CANCEL", "mfg_cancel_order", { order_id: order.id }, () => {
      setConfirmCancel(false);
      setWarnings([]);
    });
  const markDone = (id: string) => void call("MFG-STEP-DONE", "mfg_mark_step_done", { order_step_id: id }, (d) => setWarnings(Array.isArray(d) ? (d as string[]) : []));

  const material = (
    <div className="flex flex-col gap-4" data-testid="mfg-material">
      {check.length === 0 ? (
        <Note>This product has no parts in its bill yet.</Note>
      ) : (
        <table className="w-full border-collapse text-left text-body">
          <thead>
            <tr>
              <Th>Part number</Th>
              <Th>Status</Th>
              <Th>Name</Th>
              <Th right>Needed</Th>
              <Th right>In stock</Th>
              <Th right>Short</Th>
            </tr>
          </thead>
          <tbody>
            {check.map((c) => (
              <tr key={c.part_id} data-testid="mfg-material-row">
                <ListCell>
                  <Link to={paths.part(c.part_id)} className="text-text underline underline-offset-4">
                    {c.part_number}
                  </Link>
                </ListCell>
                <ListCell>{c.short > 0 ? <StatusBadge tone="danger" label="Short" /> : <StatusBadge tone="done" label="Enough" />}</ListCell>
                <ListCell>{c.part_name}</ListCell>
                <ListCell className="text-right">{qtyWords(c.needed, c.unit)}</ListCell>
                <ListCell className="text-right">{qtyWords(Math.max(c.in_stock, 0), c.unit)}</ListCell>
                <ListCell className="text-right">{c.short > 0 ? qtyWords(c.short, c.unit) : ""}</ListCell>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );

  const stepsTab =
    order.status === "planned" ? (
      <Note>The steps appear here when the order is started.</Note>
    ) : steps.length === 0 ? (
      <Note>This product has no steps.</Note>
    ) : (
      <table className="w-full border-collapse text-left text-body" data-testid="mfg-order-steps">
        <thead>
          <tr>
            <Th right>Step</Th>
            <Th>Status</Th>
            <Th>Name</Th>
            <Th>Certification needed</Th>
            <Th>Done by</Th>
            <Th>Warnings</Th>
            <Th>Done</Th>
          </tr>
        </thead>
        <tbody>
          {steps.map((s, i) => (
            <tr key={s.id} data-testid="mfg-order-step-row">
              <ListCell className="text-right">{i + 1}</ListCell>
              <ListCell>{s.done_at ? <StatusBadge tone="done" label="Done" /> : <StatusBadge tone="todo" label="To do" />}</ListCell>
              <ListCell>{s.name}</ListCell>
              <ListCell>{s.cert ?? "None"}</ListCell>
              <ListCell>{s.personName ?? ""}</ListCell>
              <ListCell>{s.warnings.length ? s.warnings.map((w) => `Warning: ${w}`).join(" ") : ""}</ListCell>
              <ListCell>
                {!s.done_at && order.status === "started" ? (
                  <Button disabled={busy} onClick={() => markDone(s.id)}>
                    Mark {s.name} done
                  </Button>
                ) : null}
              </ListCell>
            </tr>
          ))}
        </tbody>
      </table>
    );

  const top = (body: React.ReactNode) => (
    <div className="flex flex-col gap-4">
      {error ? <ErrorBox error={error} /> : null}
      <Warnings items={warnings} testId="mfg-order-warnings" />
      {body}
    </div>
  );

  const actions =
    canPlan && open ? (
      <>
        <Button disabled={busy} onClick={() => setConfirmCancel(true)}>
          Cancel order
        </Button>
        {order.status === "planned" ? (
          <Button variant="main" disabled={busy} onClick={start}>
            Start order
          </Button>
        ) : (
          <Button variant="main" disabled={busy} onClick={askFinish}>
            Finish order
          </Button>
        )}
      </>
    ) : null;

  return (
    <>
      <DetailPage
        title={`Production order ${order.number}`}
        testId="screen-mfg-order"
        badge={<OrderBadge status={order.status} />}
        facts={[
          {
            label: "Product",
            value: (
              <Link to={paths.product(order.product_id)} className="text-text underline underline-offset-4">
                {`${order.product_part_number ?? ""} · ${order.product_name ?? ""}`}
              </Link>
            ),
          },
          { label: "Quantity", value: qtyWords(order.qty) },
          { label: "Due", value: dateWords(order.due_on) || "Not set" },
          {
            label: "Job",
            value: order.job_id ? (
              <Link to={paths.job(order.job_id)} className="text-text underline underline-offset-4">
                {`Job ${order.job_number ?? ""}`}
              </Link>
            ) : (
              "None"
            ),
          },
          { label: "Parts", value: open ? (anyShort ? "Some parts are short" : "Enough of every part") : "" },
        ]}
        tabs={[
          { id: "material", label: "Material", content: top(material) },
          { id: "steps", label: "Steps", content: top(stepsTab) },
        ]}
        actions={actions}
      />
      {confirmFinish && notDone ? (
        <ConfirmDialog
          title={`Finish production order ${order.number}?`}
          message={`Warning: ${notDone} Stock moves now: the parts come out and the made parts go in.`}
          confirmLabel="Finish order"
          cancelLabel="Keep working"
          busyLabel="Finishing…"
          busy={busy}
          onConfirm={finish}
          onCancel={() => setConfirmFinish(false)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {confirmCancel ? (
        <ConfirmDialog
          title={`Cancel production order ${order.number}?`}
          message="Nothing moves in stock. A cancelled order can't be started again."
          confirmLabel="Cancel order"
          cancelLabel="Keep order"
          busyLabel="Cancelling…"
          busy={busy}
          onConfirm={cancel}
          onCancel={() => setConfirmCancel(false)}
        />
      ) : null}
    </>
  );
}
