/**
 * Business details: the field checks, shared by the screen (BusinessDetails.tsx) and its tests.
 * The database checks the same things again on save (migration 20261205100000_modules_and_setup,
 * foundation_clients_details), with the same words, so the screen can't be got around.
 * Messages: modules/foundation/SPEC.md, "Rules" and "Setup step".
 */

export const PROVINCES: ReadonlyArray<{ code: string; name: string }> = [
  { code: "AB", name: "Alberta" },
  { code: "BC", name: "British Columbia" },
  { code: "MB", name: "Manitoba" },
  { code: "NB", name: "New Brunswick" },
  { code: "NL", name: "Newfoundland and Labrador" },
  { code: "NT", name: "Northwest Territories" },
  { code: "NS", name: "Nova Scotia" },
  { code: "NU", name: "Nunavut" },
  { code: "ON", name: "Ontario" },
  { code: "PE", name: "Prince Edward Island" },
  { code: "QC", name: "Quebec" },
  { code: "SK", name: "Saskatchewan" },
  { code: "YT", name: "Yukon" },
];

export const MESSAGES = {
  legalName: "Add your legal business name.",
  street: "Add your street address.",
  city: "Add your city.",
  provinceMissing: "Choose your province or territory.",
  provinceBad: "Province must be a Canadian province or territory.",
  postalMissing: "Add your postal code.",
  postalBad: "Postal code looks like A1A 1A1.",
  phone: "Add your phone number.",
  taxMissing: "Enter your GST/HST number, or tick 'Not registered for GST/HST'.",
  taxBad: "GST/HST number looks like 123456789RT0001.",
} as const;

/** Every message the database may send back for business details, so the screen can show it. */
export const DATABASE_MESSAGES: ReadonlyArray<string> = [
  MESSAGES.provinceBad,
  MESSAGES.postalBad,
  MESSAGES.taxBad,
  MESSAGES.taxMissing,
  "Leave the GST/HST number empty when you're not registered for GST/HST.",
  "Only an admin can change this.",
];

export type Details = {
  legalName: string;
  street: string;
  city: string;
  province: string;
  postalCode: string;
  phone: string;
  taxNumber: string;
  notRegistered: boolean;
};

export type FieldName = Exclude<keyof Details, "notRegistered">;

/** The fields in screen order. */
export const FIELDS: ReadonlyArray<FieldName> = [
  "legalName",
  "street",
  "city",
  "province",
  "postalCode",
  "phone",
  "taxNumber",
];

export const EMPTY: Details = {
  legalName: "",
  street: "",
  city: "",
  province: "",
  postalCode: "",
  phone: "",
  taxNumber: "",
  notRegistered: false,
};

/** "n1r0a1" -> "N1R 0A1". Anything that isn't 6 letters and digits is only put in capitals. */
export function tidyPostalCode(value: string): string {
  const s = value.replace(/\s/g, "").toUpperCase();
  return s.length === 6 ? `${s.slice(0, 3)} ${s.slice(3)}` : s;
}

/** "123456789 rt 0001" -> "123456789RT0001". */
export function tidyTaxNumber(value: string): string {
  return value.replace(/\s/g, "").toUpperCase();
}

// Canada Post: no D, F, I, O, Q or U anywhere; no W or Z as the first letter.
const POSTAL = /^[ABCEGHJ-NPRSTVXY][0-9][ABCEGHJ-NPRSTV-Z] [0-9][ABCEGHJ-NPRSTV-Z][0-9]$/;
const TAX = /^[0-9]{9}RT[0-9]{4}$/;

/** The problem with one field, or null. Used when the admin leaves the field, and on Save. */
export function checkField(field: FieldName, d: Details): string | null {
  const v = d[field].trim();
  switch (field) {
    case "legalName":
      return v ? null : MESSAGES.legalName;
    case "street":
      return v ? null : MESSAGES.street;
    case "city":
      return v ? null : MESSAGES.city;
    case "province":
      if (!v) return MESSAGES.provinceMissing;
      return PROVINCES.some((p) => p.code === v.toUpperCase()) ? null : MESSAGES.provinceBad;
    case "postalCode":
      if (!v) return MESSAGES.postalMissing;
      return POSTAL.test(tidyPostalCode(v)) ? null : MESSAGES.postalBad;
    case "phone":
      return v ? null : MESSAGES.phone;
    case "taxNumber":
      if (d.notRegistered) return null;
      if (!v) return MESSAGES.taxMissing;
      return TAX.test(tidyTaxNumber(v)) ? null : MESSAGES.taxBad;
  }
}

/** Every field's problem (null = fine), in screen order. */
export function checkAll(d: Details): Record<FieldName, string | null> {
  const out = {} as Record<FieldName, string | null>;
  for (const f of FIELDS) out[f] = checkField(f, d);
  return out;
}

/** The columns written to public.clients. "Not registered" saves no number. */
export function toRow(d: Details) {
  return {
    legal_name: d.legalName.trim(),
    street: d.street.trim(),
    city: d.city.trim(),
    province: d.province.trim().toUpperCase(),
    postal_code: tidyPostalCode(d.postalCode.trim()),
    phone: d.phone.trim(),
    tax_registered: !d.notRegistered,
    tax_number: d.notRegistered ? null : tidyTaxNumber(d.taxNumber),
  };
}

export type ClientRow = {
  legal_name: string | null;
  street: string | null;
  city: string | null;
  province: string | null;
  postal_code: string | null;
  phone: string | null;
  tax_number: string | null;
  tax_registered: boolean | null;
};

/** What the screen shows for a saved row. Nothing chosen yet (null) shows the box unticked. */
export function fromRow(row: ClientRow): Details {
  return {
    legalName: row.legal_name ?? "",
    street: row.street ?? "",
    city: row.city ?? "",
    province: row.province ?? "",
    postalCode: row.postal_code ?? "",
    phone: row.phone ?? "",
    taxNumber: row.tax_number ?? "",
    notRegistered: row.tax_registered === false,
  };
}

export function sameDetails(a: Details, b: Details): boolean {
  return FIELDS.every((f) => a[f] === b[f]) && a.notRegistered === b.notRegistered;
}
