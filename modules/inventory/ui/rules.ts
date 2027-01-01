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
/** Slice 6.3: finishing a production order twice (manufacturing's words, from inventory_production_finish). */
export const PRODUCTION_DONE = "A done order can't change.";

const SENTENCES = [
  // Slice 6.3 (migration 20261231163100_inventory_production_stock.sql), shown by manufacturing's screens.
  /^You can't finish this: .+ is short by \S+\.$/,
  /^.+ is counted in whole units\.$/,
  /^Only \S+ of .+ (is|are) in .+\.$/,
  /^Only \S+ of .+ (is|are) on this job\.$/,
  /^Part number .+ is already used\.$/,
  /^Barcode .+ is already used\.$/,
  /^.+ has history\. Archive it instead\.$/,
  // Phase 4 wording (migration 20261218200100_inventory_phase4_words.sql, Derek X9).
  /^There's already a location called .+\.$/,
  // Slice 5.3 (migration 20261220173000_inventory_work_orders.sql).
  /^Only \S+ of .+ (is|are) on this work order\.$/,
  /^This work order is (done|cancelled)\. Parts can't be added now\.$/,
  /^That work order isn't on this job\.$/,
  // jobs' per-work-order "out means frozen" sentence (jobs_work_order_out_message), sent by inventory's functions.
  /^This work order is out on .+'s tablet\. Recall it first\.$/,
  /^.+ is archived\. Bring it back first\.$/,
  // jobs' "out means frozen" sentence (jobs_out_message), sent by inventory's functions.
  /^This job is out on .+'s tablet\. Recall it first\.$/,
  /^This job is out on a tablet\. Recall it first\.$/,
];

/** A message the database may send back here. Anything else is never shown as is. */
/** The price switch's sentence (migration 20261210500000_inventory_prices.sql), word for word. */
export const PRICE_MESSAGES = { adminOnly: "Only an admin can change this." } as const;
/** The cost and price limit (migration 20261212200700_inventory_money_limit.sql, click-through E7). */
export const LIMIT_MESSAGES = { moneyTooBig: "Enter an amount up to 999,999.99." } as const;
/** Permissions (migration 20261219184400_inventory_permissions.sql, slice 5.1): an office person switched off. */
export const PERMISSION_MESSAGES = { stockOff: "You can't change stock. Ask an admin to turn it on for you." } as const;
/** Slice 5.8 (migration 20261223181000_inventory_shelf_and_move.sql): Move stock's own sentences. */
export const SHELF_MESSAGES = {
  samePlace: "Pick a different location to move to.",
  person: "A person has to do this.",
  halfMove: "A move needs both halves: out of one location and into another.",
} as const;
/** The to-buy list's sentences (migration 20261223150500_inventory_to_buy.sql, slice 5.7), word for word. */
export const BUY_MESSAGES = {
  onlyCrew: "Only the people on this work order can ask for parts.",
  pickWhat: "Pick a part or type what's needed.",
  buyOff: "You can't order parts. Ask an admin to turn it on for you.",
  received: "This line was already received. Use Count to fix stock.",
  cancelled: "This line was cancelled.",
  chooseLocation: "Choose a location.",
  person: "A person has to do this.",
  directWrite: "Use the To buy list to change it.",
  vendor: "That vendor isn't in your business.",
} as const;

export function isDatabaseMessage(m: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(m) ||
    (Object.values(PERMISSION_MESSAGES) as string[]).includes(m) ||
    (Object.values(SHELF_MESSAGES) as string[]).includes(m) ||
    (Object.values(BUY_MESSAGES) as string[]).includes(m) ||
    (Object.values(PRICE_MESSAGES) as string[]).includes(m) ||
    (Object.values(LIMIT_MESSAGES) as string[]).includes(m) ||
    m === PRODUCTION_DONE ||
    SENTENCES.some((s) => s.test(m))
  );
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
  // Slice 5.3, the Work order page (sent to the overseer for approval).
  noWorkOrderParts: "No parts on this work order yet.",
  putParts: "Put parts on this work order",
  reviewLines: "Kept from a check-in that needs review. No stock moved for these.",
  // Slice 5.7, the to-buy list (sent to the overseer for approval).
  noBuyLines: "Nothing to buy for this work order.",
  noOpenBuy: "Nothing to buy right now.",
  noVendorYet: "No vendor yet",
  buyHow: "Things to get for this work order: a part from the parts list, or plain words.",
  receiveHow: "A part goes into the location you pick and is held for this work order.",
  noHistory: "No stock moves yet.",
  archive: "It leaves the Parts list and the tablet's parts list. Its history stays.",
  addLocation: "Parts are kept in stock locations. Add at least one, like Shop.",
  importHow: "One row per part. On hand is the stock you have now; it goes into the location named, or the first one.",
  // Explore2 #2 (overseer 2026-12-31, approved): the import ignores Cost for someone who can't see it.
  importCostsLeftOut: "Costs were left out because you can't see part cost.",
  pricesHow: "Off: techs see no prices on Parts, Part pages, jobs or the tablet. Techs never see what a part costs.",
  // Slice 5.8: the flag next to a location on the Part page's On hand tab.
  countThisPart: "Count this part",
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

/** The most a cost or price can be, in cents (999,999.99): the database refuses more, in the same words. */
export const MAX_MONEY_CENTS = 99_999_999;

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
 * hand there), as the database keeps it. Same as on hand: nothing to save, unless the location is
 * flagged "Count this part" (explore-phase5 #8): then the matching count is saved as a change of 0,
 * with no reason needed, and it clears the flag.
 */
export function checkCount(
  counted: string,
  onHand: number,
  unit: string,
  partNumber: string,
  reason: string,
  flagged = false,
): { change: number; reason: string; problem: string | null } {
  const q = parseQty(counted);
  const r = reason.trim();
  if (q === null || q < 0) return { change: 0, reason: r, problem: SCREEN_WORDS.counted };
  if (unit === "each" && !Number.isInteger(q)) return { change: 0, reason: r, problem: `${partNumber} is counted in whole units.` };
  const change = Math.round((q - onHand) * 1000) / 1000;
  if (change === 0) return { change, reason: r, problem: flagged ? null : SCREEN_WORDS.sameCount };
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
  /** Left out for a person who can't see cost (explore2 #2): they never change it. */
  cost_cents?: number;
  price_cents: number;
  barcode: string | null;
  reorder_level: number;
};
export type PartProblems = Partial<Record<keyof PartInput, string>>;

/**
 * The import's note when costs were left out (explore2 #2): the person can't see part cost and the
 * file has a cost on some row. The database ignores those costs either way.
 */
export function importCostNote(seesCost: boolean, rows: readonly Record<string, unknown>[]): string | null {
  if (seesCost) return null;
  return rows.some((r) => String(r.cost ?? "").trim() !== "") ? SCREEN_WORDS.importCostsLeftOut : null;
}

/**
 * Checks the form; returns the row to save, or the problem under each field. With seesCost false
 * (the person's "See part cost" is Off) the form has no Cost field: cost is neither checked nor
 * saved, so the part keeps its cost (explore2 #2; the database keeps it too).
 */
export function checkPart(p: PartInput, seesCost = true): { row: PartRow | null; problems: PartProblems } {
  const problems: PartProblems = {};
  const partNumber = p.partNumber.trim();
  const name = p.name.trim();
  if (!partNumber) problems.partNumber = SCREEN_WORDS.partNumber;
  if (!name) problems.name = SCREEN_WORDS.name;
  const cost = seesCost ? parseMoney(p.cost || "0") : 0;
  const price = parseMoney(p.price || "0");
  if (cost === null) problems.cost = SCREEN_WORDS.money;
  else if (cost > MAX_MONEY_CENTS) problems.cost = LIMIT_MESSAGES.moneyTooBig;
  if (price === null) problems.price = SCREEN_WORDS.money;
  else if (price > MAX_MONEY_CENTS) problems.price = LIMIT_MESSAGES.moneyTooBig;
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
      ...(seesCost ? { cost_cents: cost! } : {}),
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
  /** null: the database doesn't give this person the number (a tech: never cost; price only when
   *  the admin's switch "Techs can see part prices" is on). */
  cost_cents: number | null;
  price_cents: number | null;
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
 * A part's badges in the Parts list and on the Part page: Archived alone for an archived part;
 * otherwise Out or Low, then "Count this part" when the view flags any of its locations
 * (inventory_item_v1.warning, slice 5.8; explore-phase5 #7).
 */
export function listBadges(p: { onHand: number; reorder_level: number; archived: boolean; warning?: string | null }): Array<{
  tone: "danger" | "todo" | "neutral";
  label: string;
  testId: string;
}> {
  if (p.archived) return [{ tone: "neutral", label: "Archived", testId: "part-archived" }];
  const out: Array<{ tone: "danger" | "todo" | "neutral"; label: string; testId: string }> = [];
  const s = stockState(p);
  if (s !== "ok") out.push({ tone: STOCK_BADGE[s].tone, label: STOCK_BADGE[s].label, testId: `part-${s}` });
  if (p.warning) out.push({ tone: "todo", label: SCREEN_WORDS.countThisPart, testId: "part-count-this" });
  return out;
}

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
  /** The work order the move is on (slice 5.3); null only for a move of a job with none. */
  work_order_id?: string | null;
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

/** Does the Work order page offer "Put parts on this work order" (slice 5.3)? Stock, not out on a
 * tablet, and the work order still open or scheduled. The database checks every rule again. */
export function workOrderPartsButton(woStatus: string, canStock: boolean, out: boolean): boolean {
  return canStock && !out && (woStatus === "open" || woStatus === "scheduled");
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
  // Slice 5.8: a Move stock half shown on its own (its other half missing from the list).
  move_out: "Moved out",
  move_in: "Moved in",
  // Slice 6.3: a production order's parts out, and the part it made in.
  make_out: "Used to make",
  make_in: "Made",
};

/** The production order a move belongs to (slice 6.3), or null: "Production order 5001". */
export function productionWords(m: { production_order_no?: number | null }): string | null {
  return m.production_order_no == null ? null : `Production order ${m.production_order_no}`;
}

/** A move's quantity as it changes on hand: "+12", "-2", "+0.5 L"; a use moves no on hand. */
export function moveQtyWords(kind: string, qty: number, unit: string): string {
  const signed = kind === "allocate" || kind === "move_out" || kind === "make_out" ? -Math.abs(qty) : kind === "use" ? Math.abs(qty) : qty;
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

// ---------------------------------------------------------------- the parts import (CSV)

/**
 * The import file's columns: the header word people see, and the key inventory_import() reads.
 * The file is split into lines by customers' CSV reader (modules/customers/ui/csv.ts parseCsv,
 * passed in), so both imports read spreadsheets the same way.
 */
export const IMPORT_COLUMNS: ReadonlyArray<{ header: string; key: string; required: boolean }> = [
  { header: "Part number", key: "part_number", required: true },
  { header: "Name", key: "name", required: true },
  { header: "Category", key: "category", required: false },
  { header: "Unit", key: "unit", required: false },
  { header: "Cost", key: "cost", required: false },
  { header: "Price", key: "price", required: false },
  { header: "Barcode", key: "barcode", required: false },
  { header: "Reorder level", key: "reorder_level", required: false },
  { header: "On hand", key: "on_hand", required: false },
  { header: "Location", key: "location", required: false },
];

export const IMPORT_TEMPLATE = {
  fileName: "parts-template.csv",
  text:
    [
      "Part number,Name,Category,Unit,Cost,Price,Barcode,Reorder level,On hand,Location",
      "SK-220,\"Seal kit, hydraulic pump SK-220\",seals,each,34.00,64.50,,4,12,Shop",
      "HYD-OIL-46,Hydraulic oil AW46,hydraulic,L,4.80,9.25,,60,180,Shop",
    ].join("\r\n") + "\r\n",
};

export const IMPORT_MAX_ROWS = 2000;

/** Show a price column only when the database gave at least one price (a tech with the switch off gets none). */
export function showsPrices(parts: ReadonlyArray<{ price_cents: number | null }>): boolean {
  return parts.some((p) => p.price_cents !== null);
}

export type ImportRead = { ok: true; rows: Record<string, string | number>[] } | { ok: false; problem: string };

const sameHeader = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();

/**
 * The file's rows as inventory_import() reads them: one object per line, keyed by column, plus
 * `line`. Column order doesn't matter; header words are matched ignoring case. Refuses a file that
 * isn't the template's shape, in the same words as customers' import.
 */
export function readPartsFile(lines: ReadonlyArray<{ line: number; values: string[] }>): ImportRead {
  const head = lines[0];
  if (!head) return { ok: false, problem: "The file is empty. Download the template, fill it in and try again." };
  const index = new Map<string, number>();
  for (const [i, h] of head.values.entries()) {
    if (!h.trim()) continue;
    const col = IMPORT_COLUMNS.find((c) => sameHeader(c.header, h));
    if (!col) return { ok: false, problem: `Line ${head.line}: "${h.trim()}" isn't one of the template's columns. Use the template's first line.` };
    if (index.has(col.key)) return { ok: false, problem: `Line ${head.line}: the column "${col.header}" is there twice.` };
    index.set(col.key, i);
  }
  const missing = IMPORT_COLUMNS.filter((c) => c.required && !index.has(c.key)).map((c) => `"${c.header}"`);
  if (missing.length) {
    return { ok: false, problem: `The file needs the column${missing.length > 1 ? "s" : ""} ${missing.join(" and ")}. Use the template's first line.` };
  }
  const body = lines.slice(1);
  if (!body.length) return { ok: false, problem: "The file has no rows under its first line. Add one row per line." };
  if (body.length > IMPORT_MAX_ROWS) return { ok: false, problem: `A file can have at most ${IMPORT_MAX_ROWS} rows. Split it into smaller files.` };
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

/** The import's own sentences (the database's, in migration 20261209600100), word for word. */
export const IMPORT_MESSAGES = {
  empty: "The file has no parts in it. Use the template: one row per part.",
  unit: "Unit: use each, L, m or kg.",
  cost: "Cost: Enter an amount of 0 or more, like 64.50.",
  price: "Price: Enter an amount of 0 or more, like 64.50.",
  onHand: "On hand: Enter 0 or more.",
} as const;

// ---------------------------------------------------------------- one save at a time

/**
 * Lets one save run at a time (click-through E8: two clicks in the same instant allocated twice,
 * because both saw "not busy" before React drew the busy button). Keep one per dialog or form
 * (useRef); run() returns false, without running, while another save is still going.
 */
export class OneAtATime {
  private running = false;
  async run(save: () => Promise<void>): Promise<boolean> {
    if (this.running) return false;
    this.running = true;
    try {
      await save();
      return true;
    } finally {
      this.running = false;
    }
  }
}

/** The part form is read only (fields off, no Save) for anyone who can't change stock (E14). */
export function partFormLocked(canChange: boolean): boolean {
  return !canChange;
}

/** The Part page's buttons. Archive, Bring back and Edit are the office's (canChange); Count and
 * Receive follow the stock permission (canStock, slice 5.1; left out, canChange decides, as before).
 * An archived part offers only Bring back: Edit, Count and Receive wait until it is back
 * (Derek, DECISIONS 2026-12-18, X9). */
export type PartAction = "bringBack" | "archive" | "edit" | "count" | "receive";
export function partActions(p: { archived: boolean; canChange: boolean; canStock?: boolean }): PartAction[] {
  const stock = p.canStock ?? p.canChange;
  if (p.archived) return p.canChange ? ["bringBack"] : [];
  const out: PartAction[] = p.canChange ? ["archive", "edit"] : [];
  return stock ? [...out, "count", "receive"] : out;
}

// ---------------------------------------------------------------- slice 5.8: Move stock and the shelf

/** Move stock follows the stock permission, like Count and Receive; never on an archived part. */
export function canMoveStock(p: { archived: boolean; canStock: boolean }): boolean {
  return p.canStock && !p.archived;
}

/** "Moved 4 from Shop to Truck 2" (one line in a part's History). */
export function movedWords(qty: number, unit: string, from: string, to: string): string {
  return `Moved ${qtyWords(qty, unit)} from ${from} to ${to}`;
}

/** The Move stock dialog's own checks, before the database checks them again. */
export function checkMove(
  text: string,
  unit: string,
  partNumber: string,
  fromId: string,
  toId: string,
): { qty: number; problem?: undefined } | { qty?: undefined; problem: string } {
  if (!fromId || !toId) return { problem: SCREEN_WORDS.chooseLocation };
  if (fromId === toId) return { problem: SHELF_MESSAGES.samePlace };
  const c = checkQty(text, unit, partNumber);
  return c.problem ? { problem: c.problem } : { qty: c.qty };
}

/** The sentence after a save took a location below zero (the database writes it). */
export function isShelfSentence(m: string): boolean {
  return /^Saved\. Count this part: .+ now shows -\S+ of .+\.$/.test(m);
}

/** One line of a part's History: a move, or both halves of one Move stock as one line. */
export type HistoryLine<M> = { key: string; move: M; moved?: { from: string; to: string } };

/**
 * A part's History, newest first: the two rows of one Move stock (the same transfer_id) become
 * one line, "Moved 4 from Shop to Truck 2". A half whose other half isn't in the list shows on its
 * own ("Moved out" / "Moved in").
 */
export function historyLines<
  M extends { id: string; kind: string; location_id: string | null; transfer_id?: string | null },
>(moves: readonly M[], locationName: (id: string | null) => string): HistoryLine<M>[] {
  const pairs = new Map<string, M[]>();
  for (const m of moves) {
    if (m.transfer_id && (m.kind === "move_out" || m.kind === "move_in")) {
      const list = pairs.get(m.transfer_id) ?? [];
      list.push(m);
      pairs.set(m.transfer_id, list);
    }
  }
  const out: HistoryLine<M>[] = [];
  const done = new Set<string>();
  for (const m of moves) {
    const pair = m.transfer_id ? pairs.get(m.transfer_id) : undefined;
    const from = pair?.find((x) => x.kind === "move_out");
    const to = pair?.find((x) => x.kind === "move_in");
    if (m.transfer_id && from && to) {
      if (done.has(m.transfer_id)) continue;
      done.add(m.transfer_id);
      out.push({ key: m.transfer_id, move: from, moved: { from: locationName(from.location_id), to: locationName(to.location_id) } });
    } else {
      out.push({ key: m.id, move: m });
    }
  }
  return out;
}

// ---------------------------------------------------------------- the to-buy list (slice 5.7)

export type BuyStatus = "requested" | "ordered" | "received" | "cancelled";

/** One row of inventory_buy_v1. */
export type BuyLine = {
  id: string;
  work_order_id: string;
  job_id: string;
  job_number: number;
  work_order_number: number;
  work_order_title: string | null;
  item_id: string | null;
  part_number: string | null;
  what: string;
  qty: number;
  unit: string;
  vendor_id: string | null;
  vendor_name: string | null;
  needed_by: string | null;
  note: string | null;
  status: BuyStatus;
  requested_by_name: string | null;
  requested_at: string;
  ordered_at: string | null;
  received_at: string | null;
  received_location_name: string | null;
};

export const BUY_STATUS: Record<BuyStatus, { label: string; tone: "done" | "todo" | "danger" | "neutral" }> = {
  requested: { label: "Requested", tone: "todo" },
  ordered: { label: "Ordered", tone: "neutral" },
  received: { label: "Received", tone: "done" },
  cancelled: { label: "Cancelled", tone: "neutral" },
};

/** Still to buy: requested or ordered. */
export function buyOpen(l: { status: string }): boolean {
  return l.status === "requested" || l.status === "ordered";
}

/** "Anchor bolt 5/8 in" or "AB-58 Anchor bolt 5/8 in": what the line is for. */
export function buyWhat(l: { part_number: string | null; what: string }): string {
  return l.part_number ? `${l.part_number} ${l.what}` : l.what;
}

/** May "Add" show on the To buy tab? The person may request, and the work order is open or scheduled. */
export function buyAddButton(woStatus: string, canRequest: boolean): boolean {
  return canRequest && (woStatus === "open" || woStatus === "scheduled");
}

/** Which buttons a line offers: only with 'buy', only before it's received or cancelled. */
export function buyLineButtons(status: string, canBuy: boolean): { order: boolean; receive: boolean; cancel: boolean } {
  const open = canBuy && (status === "requested" || status === "ordered");
  return { order: open && status === "requested", receive: open, cancel: open };
}

/** How many came: blank means all of it; more than 0 and no more than the line. */
export function checkCame(text: string, l: { qty: number; unit: string; part_number: string | null }): { qty: number | null; problem: string | null } {
  if (text.trim() === "") return { qty: null, problem: null };
  const c = checkQty(text, l.unit, l.part_number ?? "");
  if (c.problem) return { qty: null, problem: c.problem };
  if (c.qty > l.qty) return { qty: null, problem: `Enter ${numberWords(l.qty)} or less.` };
  return { qty: c.qty, problem: null };
}

/** The To buy page: open lines grouped by vendor (A to Z), then "No vendor yet". */
export function buyByVendor<T extends { vendor_id: string | null; vendor_name: string | null; status: string; job_number: number; work_order_number: number }>(
  lines: readonly T[],
): Array<{ vendorId: string | null; name: string; lines: T[] }> {
  const groups = new Map<string, { vendorId: string | null; name: string; lines: T[] }>();
  for (const l of lines.filter(buyOpen)) {
    const key = l.vendor_id ?? "";
    const g = groups.get(key) ?? { vendorId: l.vendor_id, name: l.vendor_id ? (l.vendor_name ?? "") : SCREEN_WORDS.noVendorYet, lines: [] };
    g.lines.push(l);
    groups.set(key, g);
  }
  const byWo = (a: T, b: T) => a.job_number - b.job_number || a.work_order_number - b.work_order_number;
  const out = [...groups.values()].map((g) => ({ ...g, lines: [...g.lines].sort(byWo) }));
  return out.sort((a, b) => (a.vendorId === null ? 1 : b.vendorId === null ? -1 : a.name.localeCompare(b.name)));
}

// ---------------------------------------------------------------- explore-phase5 (overseer 2026-12-27)

/** After a count (#8): "Counted. 18 at Shop; the flag is cleared." when the place was flagged. */
export function countedWords(counted: number, unit: string, place: string, flagCleared: boolean): string {
  return `Counted. ${qtyWords(counted, unit)} at ${place}${flagCleared ? "; the flag is cleared." : "."}`;
}

/** After a to-buy line is received (#18): "Received 3 of BRG-22212." (came null = all of the line). */
export function receivedWords(l: { part_number: string | null; what: string; unit: string; qty: number }, came: number | null): string {
  return `Received ${qtyWords(came ?? l.qty, l.unit)} of ${l.part_number ?? l.what}.`;
}