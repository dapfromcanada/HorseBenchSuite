import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, saveError, useAskBeforeLeaving, useBusiness, useLoad } from "./data";
import { Note, NotReady } from "./parts";
import { paths, type ParentRef } from "./paths";
import {
  CHANGE_ORDER_COLUMNS,
  loadCustomers,
  loadJobTypes,
  loadMachines,
  loadParts,
  loadSites,
  QUOTE_COLUMNS,
  useCanQuote,
  type ChangeOrderView,
  type Pick,
  type QuoteLineRow,
  type QuoteView,
} from "./quoteData";
import { STYLE_WORDS, type QuoteStyle } from "./quoteRules";
import { centsText, FORM_WORDS, parseCents, QUOTE_MESSAGES } from "./rules";

type Loaded =
  | { kind: "quote"; quote: QuoteView | null; line: QuoteLineRow | null; customers: Pick[]; jobTypes: Pick[] }
  | { kind: "change_order"; co: ChangeOrderView | null; jobId: string };

type Values = {
  customer_id: string;
  site_id: string;
  equipment_id: string;
  job_type_id: string;
  title: string;
  style: QuoteStyle;
  price: string;
  hourly_rate: string;
  estimate: string;
  good_until: string;
  notes: string;
  reason: string;
};
type Errors = Partial<Record<keyof Values, string>>;

const money = (v: string) => (v.trim() === "" ? null : parseCents(v));

function check(v: Values, isQuote: boolean): Errors {
  const out: Errors = {};
  if (!v.title.trim()) out.title = FORM_WORDS.title;
  if (isQuote) {
    if (!v.customer_id) out.customer_id = QUOTE_MESSAGES.chooseCustomer;
    else if (!v.site_id) out.site_id = QUOTE_MESSAGES.chooseSite;
    if (v.style === "one_line" && (v.price.trim() === "" || money(v.price) === null)) out.price = FORM_WORDS.amount;
    if (v.style === "time_and_materials" && (v.hourly_rate.trim() === "" || money(v.hourly_rate) === null)) out.hourly_rate = FORM_WORDS.amount;
    if (v.estimate.trim() !== "" && money(v.estimate) === null) out.estimate = FORM_WORDS.amount;
  }
  return out;
}

/**
 * New quote / Change quote, New change order / Change change order (slice 5.5, Form). A quote:
 * customer, site, machine (optional), job type (optional; needed before Make job), title, style.
 * One line: its price (one line "Price"). Time and materials: the hourly rate and a rough
 * estimate (optional). Full: lines are added on the quote's page. Then good until and notes.
 * A change order: title, reason, good until. Drafts only; the database checks every rule again.
 */
export function QuoteForm({ kind }: { kind: "quote" | "change_order" }) {
  const { quoteId, changeOrderId, jobId = "" } = useParams();
  const id = kind === "quote" ? quoteId : changeOrderId;
  const canQuote = useCanQuote();
  const load = useCallback(async (): Promise<Loaded | null> => {
    if (kind === "change_order") {
      if (!id) return { kind, co: null, jobId };
      const co = must(await db().from("money_change_order_v1").select(CHANGE_ORDER_COLUMNS).eq("id", id).maybeSingle()) as ChangeOrderView | null;
      return co ? { kind, co, jobId: co.job_id } : null;
    }
    const [customers, jobTypes] = await Promise.all([loadCustomers(), loadJobTypes()]);
    if (!id) return { kind, quote: null, line: null, customers, jobTypes };
    const quote = must(await db().from("money_quote_v1").select(QUOTE_COLUMNS).eq("id", id).maybeSingle()) as QuoteView | null;
    if (!quote) return null;
    const { lines } = await loadParts({ kind: "quote", id });
    return { kind, quote, line: lines[0] ?? null, customers, jobTypes };
  }, [kind, id, jobId]);
  const title = kind === "quote" ? (id ? "Change quote" : "New quote") : id ? "Change the change order" : "New change order";
  const { state, reload } = useLoad(load, kind === "quote" ? "QUOTE-FORM" : "CHANGE-ORDER-FORM", title, kind === "quote" ? "We couldn't find that quote." : "We couldn't find that change order.");
  if (!canQuote) {
    return (
      <FormPage title={title} testId="screen-quote-form">
        <Note>{QUOTE_MESSAGES.noQuotes}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-quote-form" state={state} reload={() => void reload()} />;
  const d = state.data;
  const status = d.kind === "quote" ? d.quote?.status : d.co?.status;
  if (status && status !== "draft") {
    return (
      <FormPage title={title} testId="screen-quote-form">
        <Note testId="quote-blocked">{d.kind === "quote" ? QUOTE_MESSAGES.locked : QUOTE_MESSAGES.coLocked}</Note>
      </FormPage>
    );
  }
  return <QuoteFormView data={d} title={title} />;
}

function QuoteFormView({ data, title }: { data: Loaded; title: string }) {
  const navigate = useNavigate();
  const business = useBusiness();
  const isQuote = data.kind === "quote";
  const q = data.kind === "quote" ? data.quote : null;
  const co = data.kind === "change_order" ? data.co : null;
  const start: Values = {
    customer_id: q?.customer_id ?? "",
    site_id: q?.site_id ?? "",
    equipment_id: q?.equipment_id ?? "",
    job_type_id: q?.job_type_id ?? "",
    title: q?.title ?? co?.title ?? "",
    style: (q?.style as QuoteStyle) ?? "one_line",
    price: data.kind === "quote" && data.line ? centsText(data.line.unit_price_cents) : "",
    hourly_rate: centsText(q?.hourly_rate_cents),
    estimate: centsText(q?.estimate_cents),
    good_until: q?.good_until ?? co?.good_until ?? "",
    notes: q?.notes ?? "",
    reason: co?.reason ?? "",
  };
  const [v, setV] = useState<Values>(start);
  const [errors, setErrors] = useState<Errors>({});
  const [sites, setSites] = useState<Pick[]>([]);
  const [machines, setMachines] = useState<Pick[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = JSON.stringify(v) !== JSON.stringify(start);
  useAskBeforeLeaving(dirty && !busy);

  useEffect(() => {
    if (!isQuote || !v.customer_id) return setSites([]);
    void loadSites(v.customer_id).then(setSites, () => setSites([]));
  }, [isQuote, v.customer_id]);
  useEffect(() => {
    if (!isQuote || !v.site_id) return setMachines([]);
    void loadMachines(v.site_id).then(setMachines, () => setMachines([]));
  }, [isQuote, v.site_id]);

  const set = (k: keyof Values) => (e: { target: { value: string } }) =>
    setV((x) => {
      const n = { ...x, [k]: e.target.value };
      if (k === "customer_id") Object.assign(n, { site_id: "", equipment_id: "" });
      if (k === "site_id") n.equipment_id = "";
      return n;
    });
  const leave = (k: keyof Values) => () => setErrors((x) => ({ ...x, [k]: check(v, isQuote)[k] }));
  const back = () => {
    if (q) return void navigate(paths.quote(q.id));
    if (co) return void navigate(paths.changeOrder(co.id));
    if (data.kind === "change_order") return void navigate(paths.job(data.jobId));
    return void navigate(paths.quotes);
  };

  const save = async () => {
    if (busy) return;
    const found = check(v, isQuote);
    setErrors(found);
    if (Object.keys(found).length > 0) {
      setError(null);
      return;
    }
    setBusy(true);
    setError(null);
    const code = isQuote ? (q ? "QUOTE-CHANGE" : "QUOTE-ADD") : co ? "CHANGE-ORDER-CHANGE" : "CHANGE-ORDER-ADD";
    try {
      let ref: ParentRef;
      if (data.kind === "quote") {
        const row = {
          customer_id: v.customer_id || null,
          site_id: v.site_id || null,
          equipment_id: v.equipment_id || null,
          job_type_id: v.job_type_id || null,
          title: v.title.trim(),
          style: v.style,
          hourly_rate_cents: v.style === "time_and_materials" ? money(v.hourly_rate) : null,
          estimate_cents: v.style === "time_and_materials" ? money(v.estimate) : null,
          good_until: v.good_until || null,
          notes: v.notes.trim() || null,
        };
        const r = q
          ? await db().from("money_quotes").update(row).eq("id", q.id).select("id").single()
          : await db().from("money_quotes").insert(row).select("id").single();
        if (r.error) {
          setError(saveError(r.error, "quote", code, title, business));
          return;
        }
        ref = { kind: "quote", id: (r.data as { id: string }).id };
        if (v.style === "one_line") {
          // One line: its one "Price" line.
          const line = { kind: "other", description: "Price", qty: 1, unit_price_cents: money(v.price) ?? 0 };
          const l = data.line
            ? await db().from("money_quote_lines").update(line).eq("id", data.line.id)
            : await db().from("money_quote_lines").insert({ quote_id: ref.id, position: 1, ...line });
          if (l.error) {
            setError(saveError(l.error, "quote", code, title, business));
            return;
          }
        }
      } else {
        const row = { title: v.title.trim(), reason: v.reason.trim() || null, good_until: v.good_until || null };
        const r = co
          ? await db().from("money_change_orders").update(row).eq("id", co.id).select("id").single()
          : await db().from("money_change_orders").insert({ job_id: data.jobId, ...row }).select("id").single();
        if (r.error) {
          setError(saveError(r.error, "change order", code, title, business));
          return;
        }
        ref = { kind: "change_order", id: (r.data as { id: string }).id };
      }
      void navigate(paths.parent(ref));
    } catch {
      setError(networkError(code, title, business));
    } finally {
      setBusy(false);
    }
  };

  const opts = (xs: Pick[]) => xs.map((x) => ({ value: x.id, label: x.name }));
  return (
    <FormPage
      title={title}
      testId="screen-quote-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : isQuote ? "Save quote" : "Save change order"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {data.kind === "quote" ? (
        <>
          <SelectField id="quote-customer" label="Customer" placeholder="Choose a customer" options={opts(data.customers)} value={v.customer_id} onChange={set("customer_id")} error={errors.customer_id} />
          <SelectField id="quote-site" label="Site" placeholder="Choose a site" options={opts(sites)} value={v.site_id} onChange={set("site_id")} error={errors.site_id} />
          <SelectField id="quote-machine" label="Machine (optional)" placeholder="No machine" options={opts(machines)} value={v.equipment_id} onChange={set("equipment_id")} />
          <SelectField id="quote-job-type" label="Job type (needed to make the job)" placeholder="No job type yet" options={opts(data.jobTypes)} value={v.job_type_id} onChange={set("job_type_id")} />
        </>
      ) : null}
      <Field id="quote-title" label="Title" required value={v.title} onChange={set("title")} onBlur={leave("title")} error={errors.title} />
      {data.kind === "quote" ? (
        <>
          <SelectField
            id="quote-style"
            label="Style"
            placeholder="Choose a style"
            options={Object.entries(STYLE_WORDS).map(([value, label]) => ({ value, label }))}
            value={v.style}
            onChange={set("style")}
          />
          {v.style === "one_line" ? (
            <Field id="quote-price" label="Price ($)" required inputMode="decimal" value={v.price} onChange={set("price")} onBlur={leave("price")} error={errors.price} />
          ) : null}
          {v.style === "time_and_materials" ? (
            <>
              <Field id="quote-rate" label="Hourly rate ($)" required inputMode="decimal" value={v.hourly_rate} onChange={set("hourly_rate")} onBlur={leave("hourly_rate")} error={errors.hourly_rate} />
              <Field id="quote-estimate" label="Rough estimate ($, optional)" inputMode="decimal" value={v.estimate} onChange={set("estimate")} onBlur={leave("estimate")} error={errors.estimate} />
            </>
          ) : null}
          {v.style === "full" ? <Note>Add the lines on the quote's page after saving.</Note> : null}
        </>
      ) : (
        <Field id="quote-reason" label="Reason" value={v.reason} onChange={set("reason")} />
      )}
      <Field id="quote-good-until" label="Good until (optional)" type="date" value={v.good_until} onChange={set("good_until")} />
      {data.kind === "quote" ? <Field id="quote-notes" label="Notes (optional)" value={v.notes} onChange={set("notes")} /> : null}
    </FormPage>
  );
}
