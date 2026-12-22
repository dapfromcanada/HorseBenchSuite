import { useCallback, useState } from "react";
import { useNavigate } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { db, must, networkError, saveError, useAskBeforeLeaving, useBusiness, useIsOffice, useLoad, type SettingsRow } from "./data";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { centsText, FORM_WORDS, MESSAGES, parseCents, parsePercent, parseRate, parseWhole, QUOTE_MESSAGES, savedSettingsWords, STEP_MESSAGES } from "./rules";

const TITLE = "Money settings";

type QuoteSettings = { quotes_required: boolean; next_quote_number: number | null; default_markup_percent: number | null };
type Row = SettingsRow & Partial<QuoteSettings>;
type Data = { settings: Row | null; registered: boolean };
type Values = { rate: string; tax_name: string; tax_rate: string; terms: string; next: string; quotes: boolean; next_quote: string; markup: string };
const COLUMNS = "id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent, payment_terms_days, next_invoice_number, quotes_required, next_quote_number, default_markup_percent";
type Errors = Partial<Record<keyof Values, string>>;

function check(v: Values, registered: boolean): Errors {
  const out: Errors = {};
  const rate = parseCents(v.rate);
  if (rate === 0 || /^-/.test(v.rate.trim())) out.rate = MESSAGES.moreThanZero;
  else if (rate === null) out.rate = FORM_WORDS.amount;
  if (registered) {
    if (!v.tax_name.trim()) out.tax_name = FORM_WORDS.taxName;
    const tax = parseRate(v.tax_rate);
    if (tax === 0) out.tax_rate = MESSAGES.moreThanZero;
    else if (tax === null) out.tax_rate = FORM_WORDS.rate;
  }
  if (parseWhole(v.terms) === null) out.terms = FORM_WORDS.wholeDays;
  const next = parseWhole(v.next);
  if (next === null || next < 1) out.next = FORM_WORDS.wholeAboveZero;
  const nq = parseWhole(v.next_quote);
  if (nq === null || nq < 1) out.next_quote = FORM_WORDS.wholeAboveZero;
  if (/^-/.test(v.markup.trim())) out.markup = STEP_MESSAGES.markupBelowZero;
  else if (v.markup.trim() && parsePercent(v.markup) === null) out.markup = FORM_WORDS.rate;
  return out;
}

/**
 * Money settings (SPEC "Screens": Form; also the setup step's screen, /m/money/settings): labour
 * rate per hour, tax name and rate, payment terms, the next invoice number. A business that isn't
 * registered for GST/HST (foundation's Business details) charges no tax: the tax fields show 0 and
 * are locked. Saves the business's one money_settings row (the database fills in the business and
 * its currency), then refreshes the setup list. Office only.
 * Slice 5.5: "Quotes required" (on at the start; only an admin changes it: off hides quotes and
 * change orders everywhere) and the next quote number.
 * Slice 5.6: the default markup % for outside work orders (optional).
 */
export function MoneySettings() {
  const isOffice = useIsOffice();
  const load = useCallback(async (): Promise<Data> => {
    const [s, b] = await Promise.all([
      db().from("money_settings").select(COLUMNS).maybeSingle(),
      db().from("foundation_business_v1").select("tax_registered").maybeSingle(),
    ]);
    const business = must(b) as { tax_registered: boolean | null } | null;
    return { settings: must(s) as Row | null, registered: business?.tax_registered !== false };
  }, []);
  const { state, reload } = useLoad(load, "MONEY-SETTINGS", TITLE, "We couldn't find your money settings.");
  if (!isOffice) {
    return (
      <FormPage title={TITLE} testId="screen-money-settings">
        <Note>{MESSAGES.officeOnly}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={TITLE} testId="screen-money-settings" state={state} reload={() => void reload()} />;
  return <SettingsForm data={state.data} />;
}

function SettingsForm({ data }: { data: Data }) {
  const { settings, registered } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const { refreshSetup, state } = useSession();
  const isAdmin = state.status === "signed-in" && state.me.role === "owner";
  const [saved, setSaved] = useState<Row | null>(settings);
  const startOf = (s: Row | null): Values => ({
    rate: centsText(s?.labour_rate_cents_per_h),
    tax_name: registered ? (s?.tax_name ?? "") : "",
    tax_rate: registered ? (s?.tax_rate_percent === null || s?.tax_rate_percent === undefined ? "" : String(Number(s.tax_rate_percent))) : "0",
    terms: s?.payment_terms_days === null || s?.payment_terms_days === undefined ? "" : String(s.payment_terms_days),
    next: s?.next_invoice_number === null || s?.next_invoice_number === undefined ? "" : String(s.next_invoice_number),
    quotes: s?.quotes_required ?? true,
    next_quote: String(s?.next_quote_number ?? 1001),
    markup: s?.default_markup_percent === null || s?.default_markup_percent === undefined ? "" : String(Number(s.default_markup_percent)),
  });
  const [start, setStart] = useState<Values>(startOf(settings));
  const [v, setV] = useState<Values>(start);
  const [errors, setErrors] = useState<Errors>({});
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = JSON.stringify(v) !== JSON.stringify(start);
  useAskBeforeLeaving(dirty && !busy);

  const set = (k: Exclude<keyof Values, "quotes">) => (e: { target: { value: string } }) => {
    setDone(null);
    setV((x) => ({ ...x, [k]: e.target.value }));
  };
  const leave = (k: keyof Values) => () => setErrors((x) => ({ ...x, [k]: check(v, registered)[k] }));

  const save = async () => {
    if (busy) return;
    const found = check(v, registered);
    setErrors(found);
    setDone(null);
    if (Object.keys(found).length > 0) {
      setError(null);
      return;
    }
    setBusy(true);
    setError(null);
    const row = {
      labour_rate_cents_per_h: parseCents(v.rate),
      tax_name: registered ? v.tax_name.trim() : null,
      tax_rate_percent: registered ? parseRate(v.tax_rate) : 0,
      payment_terms_days: parseWhole(v.terms),
      next_invoice_number: parseWhole(v.next),
      next_quote_number: parseWhole(v.next_quote),
      default_markup_percent: v.markup.trim() ? parsePercent(v.markup) : null,
      // Only an admin changes it; anyone else sends it back as it was.
      quotes_required: isAdmin ? v.quotes : (saved?.quotes_required ?? true),
    };
    const columns = COLUMNS;
    try {
      const r = saved
        ? await db().from("money_settings").update(row).eq("id", saved.id).select(columns).maybeSingle()
        : await db().from("money_settings").insert(row).select(columns).maybeSingle();
      if (r.error || !r.data) {
        setError(saveError(r.error, "money settings", "MONEY-SETTINGS", TITLE, business));
        return;
      }
      const now = r.data as Row;
      setSaved(now);
      const fresh = startOf(now);
      setStart(fresh);
      setV(fresh);
      // The database moves a next number that's already used to the first free one (E14).
      setDone(savedSettingsWords(row.next_invoice_number, now.next_invoice_number ?? null));
      await refreshSetup();
    } catch {
      setError(networkError("MONEY-SETTINGS", TITLE, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={TITLE}
      testId="screen-money-settings"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.invoices)}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save settings"}
          </Button>
        </>
      }
    >
      {done ? <FormMessage>{done}</FormMessage> : null}
      {error ? <ErrorBox error={error} /> : null}
      <Field id="money-rate" label="Labour rate per hour ($)" required inputMode="decimal" value={v.rate} onChange={set("rate")} onBlur={leave("rate")} error={errors.rate} />
      <Field
        id="money-tax-name"
        label="Tax name"
        required={registered}
        disabled={!registered}
        value={v.tax_name}
        onChange={set("tax_name")}
        onBlur={leave("tax_name")}
        error={errors.tax_name}
        hint={registered ? undefined : FORM_WORDS.notRegistered}
      />
      <Field
        id="money-tax-rate"
        label="Tax rate (%)"
        required={registered}
        disabled={!registered}
        inputMode="decimal"
        value={v.tax_rate}
        onChange={set("tax_rate")}
        onBlur={leave("tax_rate")}
        error={errors.tax_rate}
      />
      <Field id="money-terms" label="Payment terms (days)" required inputMode="numeric" value={v.terms} onChange={set("terms")} onBlur={leave("terms")} error={errors.terms} />
      <Field id="money-next" label="Next invoice number" required inputMode="numeric" value={v.next} onChange={set("next")} onBlur={leave("next")} error={errors.next} />
      <CheckboxField
        id="money-quotes-required"
        label="Quotes required"
        checked={v.quotes}
        disabled={!isAdmin}
        onChange={(e) => {
          setDone(null);
          setV((x) => ({ ...x, quotes: e.target.checked }));
        }}
      />
      {!isAdmin ? <p className="m-0 text-note text-text-muted">{QUOTE_MESSAGES.adminOnly}</p> : null}
      <Field id="money-next-quote" label="Next quote number" required inputMode="numeric" value={v.next_quote} onChange={set("next_quote")} onBlur={leave("next_quote")} error={errors.next_quote} />
      <Field
        id="money-default-markup"
        label="Default markup % (optional)"
        inputMode="decimal"
        value={v.markup}
        onChange={set("markup")}
        onBlur={leave("markup")}
        error={errors.markup}
        hint="Filled in when an outside work order is billed with a markup. Blank: type it each time."
      />
    </FormPage>
  );
}
