/**
 * Manufacturing's screen rules, kept apart from React so node --test can check them
 * (tests/rules.test.ts). Every sentence the database raises is here word for word
 * (migration 20261231174500_manufacturing_slice_6_3.sql), so a refusal shows the database's own words.
 */

export const MESSAGES = {
  off: "Manufacturing isn't turned on for your business.",
  planner: "You can't plan production. Ask an admin to turn it on for you.",
  person: "A person has to do this.",
  loop: "A product can't be part of itself.",
  levels: "Keep a bill to 5 levels or fewer.",
  qty: "Enter a quantity above 0.",
  needsBill: "Add the parts this product is made of first.",
  done: "A done order can't change.",
  archived: "That product is archived.",
  part: "That part isn't in this business.",
  product: "That product isn't in this business.",
  job: "That job isn't in this business.",
  order: "That production order isn't in this business.",
  cert: "That certification isn't in this business.",
  already: "That part is already a product.",
  partFixed: "A product's part can't change. Add a new product instead.",
  archiveInstead: "Archive the product instead.",
  cancelInstead: "Cancel the order instead.",
  statusButtons: "Use Start, Finish or Cancel to change an order's status.",
  stepName: "Name the step in 60 characters or fewer.",
  minutes: "Enter minutes of 0 or more.",
  stepUsed: "That step is on a production order, so it can't be removed.",
  stepDone: "That step is already done.",
  stepsButton: "Steps are recorded with the Done button.",
  emptyBill: "This order's bill has no parts.",
  // inventory's inventory_production_finish (passed through by mfg_finish_order)
  addLocation: "Add a stock location first.",
} as const;

/** Is this one of the database's own sentences (ours, or inventory's through finishing)? */
export function isDatabaseMessage(m: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(m) ||
    /^You can't finish this: .+ is short by [0-9.]+\.$/.test(m) ||
    /^.+ is counted in whole units\.$/.test(m)
  );
}

export type OrderStatus = "planned" | "started" | "done" | "cancelled";

export const STATUS_WORDS: Record<OrderStatus, string> = {
  planned: "Planned",
  started: "Started",
  done: "Done",
  cancelled: "Cancelled",
};

export function statusTone(s: OrderStatus): "done" | "todo" | "danger" | "neutral" {
  return s === "done" ? "done" : s === "cancelled" ? "neutral" : "todo";
}

/** 16 -> "16", 2.125 -> "2.125", 4.25 m -> "4.25 m". */
export function qtyWords(n: number | string | null | undefined, unit?: string | null): string {
  if (n === null || n === undefined || n === "") return "";
  const v = Number(n);
  const s = Number.isFinite(v) ? String(Math.round(v * 1000) / 1000) : String(n);
  return unit && unit !== "each" ? `${s} ${unit}` : s;
}

/** A quantity typed in a form: above 0, at most 3 decimals. Null when fine, else the database's words. */
export function qtyProblem(text: string): string | null {
  const t = text.trim();
  if (!/^\d+(\.\d{1,3})?$/.test(t) || Number(t) <= 0) return MESSAGES.qty;
  return null;
}

/** Minutes typed in a form: 0 or more (setup minutes whole). */
export function minutesProblem(text: string, whole: boolean): string | null {
  const t = text.trim();
  const re = whole ? /^\d+$/ : /^\d+(\.\d{1,3})?$/;
  return re.test(t) ? null : MESSAGES.minutes;
}

export function stepNameProblem(text: string): string | null {
  const t = text.trim();
  return t.length >= 1 && t.length <= 60 ? null : MESSAGES.stepName;
}

/** "Dec 15, 2026" from 2026-12-15 (GUI_Standards §10), no time zone shift. */
export function dateWords(iso: string | null | undefined): string {
  if (!iso) return "";
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  if (!y || !m || !d) return iso;
  const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  return `${months[m - 1]} ${d}, ${y}`;
}

export type BomLine = { id: string; product_id: string; part_id: string; qty: number; position: number };
export type Product = { id: string; part_id: string; archived_at: string | null; notes: string | null };
export type PartInfo = { id: string; part_number: string; name: string; unit: string; archived: boolean };

/** One row of a bill as shown: the line, its level (1 = the product's own lines), and whether it is made here. */
export type BillRow = { line: BomLine; level: number; made: boolean; perOne: number };

/**
 * A product's bill with every made sub-assembly opened under its line (the "shows levels" of the
 * Product page). perOne: how many go into one of the top product. Stops at 5 levels and at a
 * product already on the way (the database refuses both; this only guards the screen).
 */
export function billRows(productId: string, products: Product[], lines: BomLine[]): BillRow[] {
  const byPart = new Map(products.map((p) => [p.part_id, p]));
  const out: BillRow[] = [];
  const walk = (pid: string, level: number, mult: number, path: string[]) => {
    const mine = lines.filter((l) => l.product_id === pid).sort((a, b) => a.position - b.position || a.id.localeCompare(b.id));
    for (const l of mine) {
      const sub = byPart.get(l.part_id);
      const made = !!sub && lines.some((x) => x.product_id === sub.id);
      out.push({ line: l, level, made: !!sub, perOne: mult * Number(l.qty) });
      if (made && sub && level < 5 && !path.includes(sub.id)) walk(sub.id, level + 1, mult * Number(l.qty), [...path, sub.id]);
    }
  };
  walk(productId, 1, 1, [productId]);
  return out;
}

/** Products list: how many lines and steps each has, and its open (planned or started) orders. */
export function countBy<T>(rows: T[], key: (r: T) => string): Map<string, number> {
  const m = new Map<string, number>();
  for (const r of rows) m.set(key(r), (m.get(key(r)) ?? 0) + 1);
  return m;
}

/** Order list filter: "" = open (planned and started), or one status, or "all". */
export function filterOrders<T extends { status: OrderStatus }>(rows: T[], filter: string): T[] {
  if (filter === "all") return rows;
  if (filter === "") return rows.filter((r) => r.status === "planned" || r.status === "started");
  return rows.filter((r) => r.status === filter);
}

/** Swap two neighbouring steps' positions: the two updates to save, or null at either end. */
export function moveStep<T extends { id: string; position: number }>(steps: T[], id: string, dir: -1 | 1): [T, T] | null {
  const sorted = [...steps].sort((a, b) => a.position - b.position || a.id.localeCompare(b.id));
  const i = sorted.findIndex((s) => s.id === id);
  const j = i + dir;
  if (i < 0 || j < 0 || j >= sorted.length) return null;
  const a = sorted[i]!;
  const b = sorted[j]!;
  const pa = a.position === b.position ? b.position + dir : b.position;
  return [{ ...a, position: pa }, { ...b, position: a.position }];
}

/**
 * Finishing with steps not done warns, never blocks (Phase 6 audit E7): the same words
 * mfg_finish_order returns, "2 of 3 steps aren't done.", or null when every step is done.
 */
export function stepsNotDone(steps: { done_at: string | null }[]): string | null {
  const open = steps.filter((s) => !s.done_at).length;
  if (open === 0) return null;
  return `${open} of ${steps.length} steps ${open === 1 ? "isn't" : "aren't"} done.`;
}