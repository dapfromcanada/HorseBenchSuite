/**
 * Parts' screen checks and words, shared by the screens and their Node tests
 * (modules/inventory/tests/rules.test.ts). The database checks the same things again on save
 * (migration 20261209500000_inventory_phase3), with the same words, so the screens can't be got
 * around. Plain TypeScript, no imports: Node runs it as is.
 *
 * The shop-facing word is "Parts", never "Inventory" (Derek, 2026-12-09).
 */

/** The database's own sentences (inventory SPEC "Rules to enforce"), word for word. */
export const MESSAGES = {
  off: "Parts isn't turned on for this business.",
  otherBusiness: "That part isn't in this business.",
  officeOnly: "Only the office can change stock.",
  noLocation: "Add a stock location first.",
  moreThanZero: "Enter more than 0.",
  countReason: "Say why the count changed.",
  history: "Stock history can't be changed. Put a mistake right with a new count.",
  jobDone: "This job is done. Parts can't be added now.",
  jobCancelled: "This job is cancelled. Parts can't be added now.",
  belowZero: "Count this part: stock went below zero.",
} as const;

/** Sentences with a name or number in them, as the database writes them. */
const SENTENCES = [
  /^.+ is counted in whole units\.$/,
  /^Only \S+ of .+ (is|are) in .+\.$/,
  /^Only \S+ of .+ (is|are) on this job\.$/,
  /^Part number .+ is already used\.$/,
  /^Barcode .+ is already used\.$/,
  /^.+ has history\. Archive it instead\.$/,
  // jobs' "out means frozen" sentence (jobs_out_message), sent by inventory's functions.
  /^This job is out on .+'s tablet\. Recall it first\.$/,
  /^This job is out on a tablet\. Recall it first\.$/,
];

/** A message the database may send back here. Anything else is never shown as is. */
export function isDatabaseMessage(m: string): boolean {
  return (Object.values(MESSAGES) as string[]).includes(m) || SENTENCES.some((s) => s.test(m));
}

/** New sentences of the screens (listed in the slice (l) report for Derek's OK). */
export const SCREEN_WORDS = {
  partNumber: "Enter a part number.",
  name: "Enter a name.",
  money: "Enter an amount of 0 or more, like 64.50.",
  reorderLevel: "Enter a reorder level of 0 or more.",
  choosePart: "Choose a part.",
  chooseLocation: "Choose a location.",
  counted: "Enter the number counted, 0 or more.",
  sameCount: "That's what's on hand already. Nothing to change.",
  noParts: "No parts yet. Choose Add part.",
  noMatch: "No parts match.",
  noLocations: "No stock locations yet. Add one to start.",
  noJobParts: "No parts on this job yet.",
  reviewLines: "Kept from a check-in that needs review. No stock moved for these.",
  noHistory: "No stock moves yet.",
  archive: "It leaves the Parts list and the tablet's parts list. Its history stays.",
  addLocation: "Parts are kept in stock locations. Add at least one, like Shop.",
} as const;

export type Unit = "each" | "L" | "m" | "kg";
export const UNITS: ReadonlyArray<{ value: Unit; label: string }> = [
  { value: "each", label: "each" },
  { value: "L", label: "L (litre)" },
  { value: "m", label: "m (metre)" },
  { value: "kg", label: "kg" },
];

// ---------------------------------------------------------------- numbers

/** "4", "2.5", "180 L": a quantity with its unit, except "each" (a plain count). */
export function qtyWords(qty: number, unit: string): string {
  const n = numberWords(qty);
  return unit === "each" ? n : `${n} ${unit}`;
}

/** 4 -> "4", 2.5 -> "2.5", 1.25 -> "1.25" (no trailing zeros, at most 3 decimals). */
export function numberWords(n: number): string {
  return String(Math.round(n * 1000) / 1000);
}

/** 6450 -> "64.50" (cents to dollars, for a column headed "($)"). */
export function moneyWords(cents: number | null | undefined): string {
  if (cents === null || cents === undefined) return "";
  const neg = cents < 0;
  const abs = Math.abs(Math.round(cents));
  const dollars = Math.floor(abs / 100).toLocaleString("en-US");
  return `${neg ? "-" : ""}${dollars}.${String(abs % 100).padStart(2, "0")}`;
}

/** "64.50", "$64.50", "64.5", "64" -> 6450; anything else (or below 0) -> null. */
export function parseMoney(text: string): number | null {
  const t = text.trim().replace(/^\$/, "").replace(/,/g, "");
  if (!/^\d+(\.\d{1,2})?$/.test(t)) return null;
  const [whole, frac = ""] = t.split(".");
  return Number(whole) * 100 + Number(frac.padEnd(2, "0"));
}

/** A typed quantity: a number, or null when it isn't one. */
export function parseQty(text: string): number | null {
  const t = text.trim().replace(/,/g, "");
  if (!/^-?\d+(\.\d+)?$/.test(t)) return null;
  return Number(t);
}

/** The quantity rules the database checks too: more than 0; whole units for "each". */
export function checkQty(text: string, unit: string, partNumber: string): { qty: number; problem: string | null } {
  const q = parseQty(text);
  if (q === null || q <= 0) return { qty: 0, problem: MESSAGES.moreThanZero };
  if (unit === "each" && !Number.isInteger(q)) return { qty: q, problem: `${partNumber} is counted in whole units.` };
  return { qty: q, problem: null };
}

/**
 * Count: the person types what is on the shelf; the move saved is the change (counted minus on
 * hand there), as the database keeps it. Same as on hand: nothing to save.
 */
export function checkCount(
  counted: string,
  onHand: number,
  unit: string,
  partNumber: string,
  reason: string,
): { change: number; reason: string; problem: string | null } {
  const q = parseQty(counted);
  const r = reason.trim();
  if (q === null || q < 0) return { change: 0, reason: r, problem: SCREEN_WORDS.counted };
  if (unit === "each" && !Number.isInteger(q)) return { change: 0, reason: r, problem: `${partNumber} is counted in whole units.` };
  const change = Math.round((q - onHand) * 1000) / 1000;
  if (change === 0) return { change, reason: r, problem: SCREEN_WORDS.sameCount };
  if (!r) return { change, reason: r, problem: MESSAGES.countReason };
  return { change, reason: r, problem: null };
}

// ---------------------------------------------------------------- the part form

export type PartInput = {
  partNumber: string;
  name: string;
  category: string;
  unit: string;
  cost: string;
  price: string;
  barcode: string;
  reorderLevel: string;
};
export type PartRow = {
  part_number: string;
  name: string;
  category: string | null;
  unit: Unit;
  cost_cents: number;
  price_cents: number;
  barcode: string | null;
  reorder_level: number;
};
export type PartProblems = Partial<Record<keyof PartInput, string>>;

/** Checks the form; returns the row to save, or the problem under each field. */
export function checkPart(p: PartInput): { row: PartRow | null; problems: PartProblems } {
  const problems: PartProblems = {};
  const partNumber = p.partNumber.trim();
  const name = p.name.trim();
  if (!partNumber) problems.partNumber = SCREEN_WORDS.partNumber;
  if (!name) problems.name = SCREEN_WORDS.name;
  const cost = parseMoney(p.cost || "0");
  const price = parseMoney(p.price || "0");
  if (cost === null) problems.cost = SCREEN_WORDS.money;
  if (price === null) problems.price = SCREEN_WORDS.money;
  const level = parseQty(p.reorderLevel || "0");
  if (level === null || level < 0) problems.reorderLevel = SCREEN_WORDS.reorderLevel;
  const unit = (UNITS.find((u) => u.value === p.unit)?.value ?? "each") as Unit;
  if (Object.keys(problems).length) return { row: null, problems };
  return {
    row: {
      part_number: partNumber,
      name,
      category: p.category.trim() || null,
      unit,
      cost_cents: cost!,
      price_cents: price!,
      barcode: p.barcode.trim() || null,
      reorder_level: level!,
    },
    problems,
  };
}

// ---------------------------------------------------------------- stock, by part

/** One row of inventory_item_v1 (one per part per location; location null when it has none). */
export type StockRow = {
  id: string;
  part_number: string;
  name: string;
  category: string | null;
  unit: string;
  cost_cents: number;
  price_cents: number;
  currency: string;
  barcode: string | null;
  reorder_level: number;
  archived: boolean;
  location_id: string | null;
  location_name: string | null;
  on_hand: number;
  allocated: number;
  low: boolean;
  warning: string | null;
};

export type Part = Omit<StockRow, "location_id" | "location_name" | "on_hand" | "allocated" | "low" | "warning"> & {
  onHand: number;
  allocated: number;
  /** Per location, by name. */
  places: Array<{ locationId: string; name: string; onHand: number; allocated: number; warning: string | null }>;
  warning: string | null;
};

/** The view's rows, one per part, with on hand and allocated added up over its locations. */
export function partsFromRows(rows: readonly StockRow[]): Part[] {
  const byId = new Map<string, Part>();
  for (const r of rows) {
    let p = byId.get(r.id);
    if (!p) {
      p = {
        id: r.id,
        part_number: r.part_number,
        name: r.name,
        category: r.category,
        unit: r.unit,
        cost_cents: r.cost_cents,
        price_cents: r.price_cents,
        currency: r.currency,
        barcode: r.barcode,
        reorder_level: Number(r.reorder_level),
        archived: r.archived,
        onHand: 0,
        allocated: 0,
        places: [],
        warning: null,
      };
      byId.set(r.id, p);
    }
    p.onHand += Number(r.on_hand);
    p.allocated += Number(r.allocated);
    if (r.warning) p.warning = r.warning;
    if (r.location_id) {
      p.places.push({ locationId: r.location_id, name: r.location_name ?? "", onHand: Number(r.on_hand), allocated: Number(r.allocated), warning: r.warning });
    }
  }
  const parts = [...byId.values()];
  for (const p of parts) p.places.sort((a, b) => a.name.localeCompare(b.name));
  return parts.sort((a, b) => a.part_number.localeCompare(b.part_number));
}

export type StockState = "out" | "low" | "ok";

/**
 * The list's badge (inventory SPEC: `low` is on hand at or below the reorder level):
 *   Out  on hand 0 or less (red)
 *   Low  on hand above 0 and at or below the reorder level (amber)
 * The seed's README counts "below reorder level" as strictly under it (5 parts); the badge
 * follows the SPEC (6 Low + 3 Out at Grand River): reorder when stock reaches the level.
 */
export function stockState(p: { onHand: number; reorder_level: number }): StockState {
  if (p.onHand <= 0) return "out";
  if (p.onHand <= Number(p.reorder_level)) return "low";
  return "ok";
}

export const STOCK_BADGE: Record<Exclude<StockState, "ok">, { tone: "danger" | "todo"; label: string }> = {
  out: { tone: "danger", label: "Out" },
  low: { tone: "todo", label: "Low" },
};

/**
 * The list's search: part number, name or barcode, any case. A scanner types the barcode and
 * Enter; an exact barcode or part number match is listed first.
 */
export function filterParts(
  parts: readonly Part[],
  f: { search: string; category: string; showArchived: boolean },
): Part[] {
  const words = f.search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const exact = f.search.trim().toLowerCase();
  return parts
    .filter((p) => f.showArchived || !p.archived)
    .filter((p) => !f.category || (p.category ?? "") === f.category)
    .filter((p) => {
      const text = [p.part_number, p.name, p.barcode ?? ""].join("\n").toLowerCase();
      return words.every((w) => text.includes(w));
    })
    .sort((a, b) => {
      const ea = exact && ((a.barcode ?? "").toLowerCase() === exact || a.part_number.toLowerCase() === exact) ? 0 : 1;
      const eb = exact && ((b.barcode ?? "").toLowerCase() === exact || b.part_number.toLowerCase() === exact) ? 0 : 1;
      return ea - eb || a.part_number.localeCompare(b.part_number);
    });
}

/** The categories in use, for the filter: "bearings" -> "Bearings". */
export function categoryWords(c: string): string {
  return c ? c.charAt(0).toUpperCase() + c.slice(1) : c;
}

// ---------------------------------------------------------------- a job's parts

/** One row of inventory_job_parts_v1. */
export type JobMove = {
  job_id: string;
  move_id: string;
  kind: "allocate" | "use" | "return";
  item_id: string;
  part_number: string;
  name: string;
  unit: string;
  qty: number;
  price_cents: number | null;
  currency: string;
  location_id: string | null;
  location_name: string | null;
  checkin_id: string | null;
  needs_review: boolean;
  at: string;
};

export type JobPart = {
  itemId: string;
  partNumber: string;
  name: string;
  unit: string;
  allocated: number;
  used: number;
  returned: number;
  /** Still on the job: allocated - used - returned. */
  holding: number;
  /** Each price used at, in cents (the sell price on the day it was used). */
  prices: number[];
};

/** A job's moves, one line per part; needs-review lines kept apart (they move no stock). */
export function jobParts(moves: readonly JobMove[]): { parts: JobPart[]; review: JobMove[] } {
  const by = new Map<string, JobPart>();
  const review: JobMove[] = [];
  for (const m of moves) {
    if (m.needs_review) {
      review.push(m);
      continue;
    }
    let p = by.get(m.item_id);
    if (!p) {
      p = { itemId: m.item_id, partNumber: m.part_number, name: m.name, unit: m.unit, allocated: 0, used: 0, returned: 0, holding: 0, prices: [] };
      by.set(m.item_id, p);
    }
    const q = Number(m.qty);
    if (m.kind === "allocate") p.allocated += q;
    if (m.kind === "use") {
      p.used += q;
      if (m.price_cents !== null && !p.prices.includes(m.price_cents)) p.prices.push(m.price_cents);
    }
    if (m.kind === "return") p.returned += q;
  }
  const parts = [...by.values()];
  for (const p of parts) p.holding = Math.round((p.allocated - p.used - p.returned) * 1000) / 1000;
  review.sort((a, b) => a.part_number.localeCompare(b.part_number));
  return { parts: parts.sort((a, b) => a.partNumber.localeCompare(b.partNumber)), review };
}

/** Which buttons the Job page's Parts tab offers (the database checks every rule again). */
export function jobPartsButtons(status: string, canChange: boolean, out: boolean): { add: boolean; ret: boolean; use: boolean } {
  if (!canChange || out || status === "checked_out" || status === "cancelled") return { add: false, ret: false, use: false };
  const live = status === "open" || status === "scheduled";
  return { add: live, ret: live || status === "done", use: live || status === "done" };
}

// ---------------------------------------------------------------- history

export const MOVE_WORDS: Record<string, string> = {
  receive: "Received",
  count: "Counted",
  allocate: "Put on job",
  use: "Used",
  return: "Returned",
};

/** A move's quantity as it changes on hand: "+12", "-2", "+0.5 L"; a use moves no on hand. */
export function moveQtyWords(kind: string, qty: number, unit: string): string {
  const signed = kind === "allocate" ? -Math.abs(qty) : kind === "use" ? Math.abs(qty) : qty;
  const words = qtyWords(Math.abs(signed), unit);
  if (kind === "use") return words;
  return `${signed < 0 ? "-" : "+"}${words}`;
}

/** "2026-12-05" -> "Dec 5, 2026" (a date with no time: never shifted by time zone). */
export function dateWords(day: string | null | undefined): string {
  if (!day) return "";
  const [y, m, d] = day.slice(0, 10).split("-").map(Number);
  if (!y || !m || !d) return "";
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** The shop's own day of a moment (its time zone), as YYYY-MM-DD. */
export function shopDay(at: string, timeZone: string): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone }).format(new Date(at));
}
