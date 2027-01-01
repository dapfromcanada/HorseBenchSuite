/**
 * manuals' screen checks and words (modules/manuals/SPEC.md "Screens" and "Rules to enforce"),
 * shared by the screens and their Node tests (modules/manuals/tests/rules.test.ts). The database
 * and the converter check everything again; these only keep the screen honest. Plain
 * TypeScript, no imports: Node runs it as is.
 */

/** The SPEC's words (the migration's manuals_word() and service/hbs_manuals/words.py), and ai's. */
export const MESSAGES = {
  off: "Manuals isn't turned on for your business.",
  cant: "You can't add or archive manuals. Ask an admin to turn it on for you.",
  pdf: "Upload a PDF.",
  size: "That file is too big. Keep it under 50 MB.",
  scanned: "We couldn't read any text in this PDF. Scanned manuals aren't supported yet.",
  title: "Give the manual a title of 120 characters or fewer.",
  make: "Keep the make and model to 60 characters or fewer.",
  missing: "That manual isn't there.",
  addOne: "Add a manual first.",
  notFound: "I couldn't find that in your manuals.", // ai's (modules/ai/service/hbs_ai/manuals.py)
  // The screens' own (not in the spec's table):
  chooseFile: "Choose the PDF to upload.",
  uploadFailed: "The file didn't upload. Check your connection and try again.",
  readBroken: "Reading manuals isn't working right now. Try again later.",
  askBroken: "AI help isn't working right now. Try again later.", // ai's MSG_BROKEN
  typeQuestion: "Type a question.",
  longQuestion: "Keep the question under 500 characters.",
  offline: "Manuals need a connection.",
  signIn: "Sign in to your business first.",
} as const;

/** Words of the screens. */
export const WORDS = {
  listTitle: "Manuals",
  addTitle: "Add manual",
  addButton: "Add manual",
  adding: "Adding…",
  processing: "Processing…",
  ready: "Ready. Its pages can be searched now.",
  openManual: "Open manual",
  addAnother: "Add another",
  backToManuals: "Back to manuals",
  cancel: "Cancel",
  titleLabel: "Title",
  makeLabel: "Make",
  modelLabel: "Model",
  fileLabel: "PDF file",
  fileHint: "A PDF with text in it, up to 50 MB.",
  searchLabel: "Search the manuals' pages",
  searchButton: "Search",
  showArchived: "Show archived",
  colTitle: "Title",
  colStatus: "Status",
  colMake: "Make",
  colModel: "Model",
  colPages: "Pages",
  colAdded: "Added",
  colManual: "Manual",
  colPage: "Page",
  colFound: "Found",
  empty: "No manuals yet. Add your first manual.",
  emptyCantAdd: "No manuals yet.",
  noMatch: "No manuals match. Try other words, or tick \"Show archived\".",
  noHits: "No pages match. Try other words.",
  resultsTitle: "Search results",
  clearSearch: "Clear search",
  loading: "Loading…",
  tryAgain: "Try again",
  archive: "Archive",
  putBack: "Put back",
  openPdf: "Open the PDF",
  openPdfAtPage: (page: number) => `Open the PDF at page ${page}`,
  pagesTab: "Pages",
  pageTitle: (page: number) => `Page ${page}`,
  noPages: "No pages yet.",
  factMake: "Make",
  factModel: "Model",
  factPages: "Pages",
  factStatus: "Status",
  factAdded: "Added",
  factWhy: "Why it failed",
  askTitle: "Ask the manuals",
  askLabel: "Your question",
  askButton: "Ask",
  asking: "Asking…",
} as const;

export const MAX_BYTES = 50 * 1024 * 1024;
export const MAX_TITLE = 120;
export const MAX_MAKE = 60;
export const MAX_QUESTION = 500;

export function checkTitle(text: string): string | null {
  const t = text.trim();
  return t.length < 1 || t.length > MAX_TITLE ? MESSAGES.title : null;
}

export function checkMakeModel(text: string): string | null {
  return text.trim().length > MAX_MAKE ? MESSAGES.make : null;
}

/** The chosen file: a name ending in .pdf (as the database checks), not empty, 50 MB at most. */
export function checkFile(file: { name: string; size: number } | null): string | null {
  if (!file) return MESSAGES.chooseFile;
  if (!/.\.pdf$/i.test(file.name.trim()) || file.size < 1) return MESSAGES.pdf;
  if (file.size > MAX_BYTES) return MESSAGES.size;
  return null;
}

export function checkQuestion(text: string): string | null {
  const q = text.trim();
  if (!q) return MESSAGES.typeQuestion;
  if (q.length > MAX_QUESTION) return MESSAGES.longQuestion;
  return null;
}

export type Tone = "done" | "todo" | "danger" | "neutral";

export function statusBadge(status: string, archivedAt: string | null): { tone: Tone; label: string } {
  if (archivedAt) return { tone: "neutral", label: "Archived" };
  if (status === "ready") return { tone: "done", label: "Ready" };
  if (status === "failed") return { tone: "danger", label: "Failed" };
  return { tone: "todo", label: "Processing" };
}

/** The search's snippet in pieces: the words found are between chr(1) and chr(2). */
export function markParts(snippet: string): { text: string; marked: boolean }[] {
  const parts: { text: string; marked: boolean }[] = [];
  let marked = false;
  let text = "";
  const push = () => {
    if (!text) return;
    const last = parts[parts.length - 1];
    if (last && last.marked === marked) last.text += text;
    else parts.push({ text, marked });
    text = "";
  };
  for (const ch of snippet) {
    if (ch === "\u0001") {
      push();
      marked = true;
    } else if (ch === "\u0002") {
      push();
      marked = false;
    } else {
      text += ch;
    }
  }
  push();
  return parts;
}

export function matchesManual(m: { title: string; make: string | null; model: string | null }, words: string): boolean {
  const w = words.trim().toLowerCase();
  if (!w) return true;
  return [m.title, m.make ?? "", m.model ?? ""].join("\n").toLowerCase().includes(w);
}

export type ConvertResult = { status: "ready" | "failed" | "processing" | "error"; message: string; pages: number };

/** The converter's answer (POST /convert); anything else is "not working". */
export function readConvertResult(json: unknown): ConvertResult {
  const o = (json ?? {}) as Record<string, unknown>;
  const status = o.status;
  if ((status === "ready" || status === "failed" || status === "processing" || status === "error") && typeof o.message === "string") {
    const pages = typeof o.pages === "number" && Number.isFinite(o.pages) ? o.pages : 0;
    return { status, message: o.message || (status === "ready" ? "Ready." : MESSAGES.readBroken), pages };
  }
  return { status: "error", message: MESSAGES.readBroken, pages: 0 };
}

export type Cite = { manual_id: string; title: string; page: number };
export type Answer = { status: string; message: string; cites: Cite[] };

/**
 * ai's answer (POST /manuals/ask). Cites only when answered, and an "answered" with no good cite
 * is shown as not found: an answer about a machine with no page to check is never shown.
 */
export function readAnswer(json: unknown): Answer {
  const o = (json ?? {}) as Record<string, unknown>;
  if (typeof o.status !== "string" || typeof o.message !== "string") {
    return { status: "error", message: MESSAGES.askBroken, cites: [] };
  }
  const raw = Array.isArray(o.cites) ? o.cites : [];
  const cites = raw.filter(
    (c): c is Cite =>
      !!c &&
      typeof (c as Cite).manual_id === "string" &&
      typeof (c as Cite).title === "string" &&
      typeof (c as Cite).page === "number" &&
      Number.isInteger((c as Cite).page) &&
      (c as Cite).page >= 1,
  );
  if (o.status === "answered") {
    if (cites.length === 0 || cites.length !== raw.length) return { status: "no_answer", message: MESSAGES.notFound, cites: [] };
    return { status: "answered", message: o.message, cites };
  }
  return { status: o.status, message: o.message, cites: [] };
}

export function citeWords(c: Cite): string {
  return `From: ${c.title}, page ${c.page}`;
}

/** "Nov 30, 2026" (GUI_Standards.md §10). */
export function dateWords(iso: string | null): string {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
}
