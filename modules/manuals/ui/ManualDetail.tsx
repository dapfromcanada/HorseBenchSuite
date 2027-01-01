import { useCallback, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { loadManual, pdfLink, setArchived, specMessage, useCanManage, useLoad, useMe } from "./data";
import { manualsPaths } from "./paths";
import { dateWords, MESSAGES, statusBadge, WORDS } from "./rules";

const SCREEN = "Manual";

/**
 * One manual (SPEC "Screens": Detail page): title with its status badge; key facts (make, model,
 * pages, status, added, why it failed); the Pages tab lists every page, the open one (?page=N,
 * from a search hit or an answer's link) shown in full; "Open the PDF" (at the open page).
 * Archive / Put back for a person with the `manuals` switch. Another business's manual (or none)
 * shows "That manual isn't there." (the wall: not found).
 */
export function ManualDetail() {
  const { id = "" } = useParams();
  const [params, setParams] = useSearchParams();
  const openPage = Number(params.get("page")) || null;
  const canManage = useCanManage();
  const { business } = useMe();
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const { state, reload } = useLoad(useCallback(() => loadManual(id), [id]), "MANUALS-ONE", SCREEN);

  if (state.status === "loading") return <p className="m-0 text-body text-text-muted">{WORDS.loading}</p>;
  if (state.status === "failed") return <ErrorBox error={state.error} />;
  if (!state.data) {
    return (
      <div className="flex flex-col gap-4" data-testid="screen-manual-missing">
        <ErrorBox error={makeError(MESSAGES.missing, "MANUALS-NOT-THERE", SCREEN, business)} />
        <Link to={manualsPaths.list} className="text-body text-text underline underline-offset-4">
          {WORDS.backToManuals}
        </Link>
      </div>
    );
  }

  const { manual, pages } = state.data;
  const b = statusBadge(manual.status, manual.archived_at);

  const open = async (page?: number) => {
    // Open the window first (a browser allows a pop-up only straight from the click), then point it at the file.
    const win = window.open("", "_blank");
    try {
      const url = await pdfLink(manual.file_path, page);
      if (win) {
        win.opener = null;
        win.location.href = url;
      } else {
        window.location.href = url;
      }
    } catch {
      win?.close();
      setProblem(CANT_REACH_MESSAGE);
    }
  };

  const archive = async (archived: boolean) => {
    if (busy) return;
    setBusy(true);
    setProblem(null);
    try {
      await setArchived(manual.id, archived);
      await reload();
    } catch (e) {
      setProblem(specMessage(e) ?? CANT_REACH_MESSAGE);
    }
    setBusy(false);
  };

  const facts = [
    { label: WORDS.factMake, value: manual.make ?? "" },
    { label: WORDS.factModel, value: manual.model ?? "" },
    { label: WORDS.factPages, value: manual.pages != null ? String(manual.pages) : "" },
    { label: WORDS.factStatus, value: b.label },
    { label: WORDS.factAdded, value: dateWords(manual.created_at) },
    ...(manual.failed_reason ? [{ label: WORDS.factWhy, value: manual.failed_reason }] : []),
  ];

  const actions = (
    <>
      {canManage ? (
        <Button variant="neutral" disabled={busy} onClick={() => void archive(!manual.archived_at)}>
          {manual.archived_at ? WORDS.putBack : WORDS.archive}
        </Button>
      ) : null}
      {manual.status !== "failed" ? (
        <Button variant="main" onClick={() => void open(openPage ?? undefined)}>
          {openPage ? WORDS.openPdfAtPage(openPage) : WORDS.openPdf}
        </Button>
      ) : null}
    </>
  );

  const pagesTab = (
    <div className="flex flex-col gap-4" data-testid="manual-pages">
      {problem ? <ErrorBox error={makeError(problem, "MANUALS-ACTION", SCREEN, business)} /> : null}
      {pages.length === 0 ? (
        <p className="m-0 text-body text-text-muted">{manual.failed_reason ?? WORDS.noPages}</p>
      ) : (
        pages.map((p) => (
          <section
            key={p.page}
            data-testid={`manual-page-${p.page}`}
            className="flex flex-col gap-2 rounded-card border border-border bg-surface p-4"
          >
            <h3 className="m-0 text-emphasis font-semibold text-text">
              {openPage === p.page ? (
                WORDS.pageTitle(p.page)
              ) : (
                <button
                  type="button"
                  className="text-text underline underline-offset-4"
                  onClick={() => setParams({ page: String(p.page) })}
                >
                  {WORDS.pageTitle(p.page)}
                </button>
              )}
            </h3>
            <p className="m-0 whitespace-pre-wrap text-body text-text wrap-anywhere">
              {openPage === p.page ? p.body : p.body.slice(0, 160) + (p.body.length > 160 ? "…" : "")}
            </p>
          </section>
        ))
      )}
    </div>
  );

  return (
    <DetailPage
      title={manual.title}
      badge={<StatusBadge tone={b.tone} label={b.label} />}
      facts={facts}
      actions={actions}
      testId="screen-manual"
      tabs={[{ id: "pages", label: WORDS.pagesTab, content: pagesTab }]}
    />
  );
}
