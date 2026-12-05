/**
 * Reading an import file (modules/customers/SPEC.md "Import customers"). The screen reads the
 * CSV here, turns each line into a row object, and sends the rows to customers_import() (preview,
 * then save). Every problem with the values is found by the database; this file only finds
 * problems with the file itself (no header, unknown or missing columns, too many columns).
 *
 * CSV as spreadsheets write it (RFC 4180): commas, "quoted" values with "" for a quote and line
 * breaks inside quotes, \r\n or \n line ends, an optional byte-order mark. Blank lines are skipped
 * but keep their line numbers, so "line 7" is line 7 in the person's spreadsheet.
 */

export type ImportKind = "customers" | "equipment";

/** Each file's columns: the header word people see, and the key the database reads. */
export const COLUMNS: Record<ImportKind, ReadonlyArray<{ header: string; key: string; required: boolean }>> = {
  customers: [
    { header: "Customer", key: "customer", required: true },
    { header: "Contact", key: "contact", required: false },
    { header: "Phone", key: "phone", required: false },
    { header: "Email", key: "email", required: false },
    { header: "Notes", key: "notes", required: false },
    { header: "Site", key: "site", required: true },
    { header: "Street", key: "street", required: false },
    { header: "City", key: "city", required: false },
    { header: "Province", key: "province", required: false },
    { header: "Postal code", key: "postal_code", required: false },
    { header: "Site notes", key: "site_notes", required: false },
  ],
  equipment: [
    { header: "Customer", key: "customer", required: true },
    { header: "Site", key: "site", required: true },
    { header: "Equipment", key: "name", required: true },
    { header: "Make", key: "make", required: false },
    { header: "Model", key: "model", required: false },
    { header: "Serial", key: "serial", required: false },
    { header: "Notes", key: "notes", required: false },
  ],
};

/** The template files people download: the header and two example rows each. */
export const TEMPLATES: Record<ImportKind, { fileName: string; text: string }> = {
  customers: {
    fileName: "customers-template.csv",
    text:
      [
        "Customer,Contact,Phone,Email,Notes,Site,Street,City,Province,Postal code,Site notes",
        "Paris Plains Dairy,Hannah Vos,519-555-0177,hannah@example.com,,Main barn,2310 Paris Plains Church Rd,Paris,ON,N3L 0A1,",
        "Paris Plains Dairy,,,,,Feed shed,2310 Paris Plains Church Rd,Paris,ON,N3L 0A1,Behind the silo",
      ].join("\r\n") + "\r\n",
  },
  equipment: {
    fileName: "equipment-template.csv",
    text:
      [
        "Customer,Site,Equipment,Make,Model,Serial,Notes",
        "Paris Plains Dairy,Main barn,Milk pump #2,DeLaval,,DL-MP-40113,",
        "Paris Plains Dairy,Feed shed,Feed mixer,Jaylor,,JY-5575,",
      ].join("\r\n") + "\r\n",
  },
};

export const MAX_ROWS = 2000;

/** Splits CSV text into lines of values, each with its line number in the file (from 1). */
export function parseCsv(text: string): { line: number; values: string[] }[] {
  const out: { line: number; values: string[] }[] = [];
  const s = text.startsWith("﻿") ? text.slice(1) : text;
  let values: string[] = [];
  let value = "";
  let quoted = false;
  let line = 1;
  let startLine = 1;
  let i = 0;
  const endRow = () => {
    values.push(value);
    if (!(values.length === 1 && values[0]!.trim() === "")) out.push({ line: startLine, values });
    values = [];
    value = "";
  };
  while (i < s.length) {
    const ch = s[i]!;
    if (quoted) {
      if (ch === '"') {
        if (s[i + 1] === '"') {
          value += '"';
          i += 2;
          continue;
        }
        quoted = false;
      } else {
        if (ch === "\n") line += 1;
        value += ch;
      }
      i += 1;
      continue;
    }
    if (ch === '"' && value === "") {
      quoted = true;
    } else if (ch === ",") {
      values.push(value);
      value = "";
    } else if (ch === "\r" || ch === "\n") {
      if (ch === "\r" && s[i + 1] === "\n") i += 1;
      endRow();
      line += 1;
      startLine = line;
    } else {
      value += ch;
    }
    i += 1;
  }
  if (value !== "" || values.length > 0) endRow();
  return out;
}

export type ReadResult =
  | { ok: true; rows: Record<string, string | number>[] }
  | { ok: false; problem: string };

function same(a: string, b: string): boolean {
  return a.trim().toLowerCase() === b.trim().toLowerCase();
}

/**
 * The file's rows as the database reads them: one object per line, keyed by column, plus `line`.
 * Column order doesn't matter; header words are matched ignoring case. Refuses a file that isn't
 * the template's shape, with plain words.
 */
export function readImportFile(kind: ImportKind, text: string): ReadResult {
  const lines = parseCsv(text);
  const head = lines[0];
  if (!head) return { ok: false, problem: "The file is empty. Download the template, fill it in and try again." };
  const columns = COLUMNS[kind];
  const index = new Map<string, number>();
  for (const [i, h] of head.values.entries()) {
    if (!h.trim()) continue;
    const col = columns.find((c) => same(c.header, h));
    if (!col) {
      return {
        ok: false,
        problem: `Line ${head.line}: "${h.trim()}" isn't one of the template's columns. Use the template's first line.`,
      };
    }
    if (index.has(col.key)) return { ok: false, problem: `Line ${head.line}: the column "${col.header}" is there twice.` };
    index.set(col.key, i);
  }
  const missing = columns.filter((c) => c.required && !index.has(c.key)).map((c) => `"${c.header}"`);
  if (missing.length) {
    return { ok: false, problem: `The file needs the column${missing.length > 1 ? "s" : ""} ${missing.join(" and ")}. Use the template's first line.` };
  }
  const body = lines.slice(1);
  if (!body.length) return { ok: false, problem: "The file has no rows under its first line. Add one row per line." };
  if (body.length > MAX_ROWS) {
    return { ok: false, problem: `A file can have at most ${MAX_ROWS} rows. Split it into smaller files.` };
  }
  const rows: Record<string, string | number>[] = [];
  for (const l of body) {
    if (l.values.length > head.values.length && l.values.slice(head.values.length).some((v) => v.trim())) {
      return { ok: false, problem: `Line ${l.line} has more values than the first line has columns. Check for an extra comma.` };
    }
    const row: Record<string, string | number> = { line: l.line };
    for (const [key, i] of index) row[key] = l.values[i] ?? "";
    rows.push(row);
  }
  return { ok: true, rows };
}
