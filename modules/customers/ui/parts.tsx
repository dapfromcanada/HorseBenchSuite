import type { ReactNode } from "react";

/**
 * Plain words inside a tab or list: an empty state, "Loading…", "Jobs come in a later step".
 * The other layout pieces (DetailPage, SearchRow, ConfirmDialog) now come from the shell's
 * apps/web/src/components/app/.
 */
export function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}
