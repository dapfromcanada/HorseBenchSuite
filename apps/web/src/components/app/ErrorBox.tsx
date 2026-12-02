import { CircleAlert } from "lucide-react";
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { copyText, detailLines, type AppError } from "@/lib/errors";

/**
 * The one way to show an error (GUI_Standards.md §5): what happened and what to do next in
 * plain words, a details box (error code, date and time, screen, business), and "Copy details",
 * which copies the message and the details so the person can paste them to us.
 */
export function ErrorBox({ error }: { error: AppError }) {
  const [copied, setCopied] = useState<"no" | "yes" | "failed">("no");

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(copyText(error));
      setCopied("yes");
    } catch {
      setCopied("failed");
    }
  };

  return (
    <div
      role="alert"
      className="flex flex-col gap-3 rounded-card border border-danger-text bg-danger-bg p-4 text-danger-text"
    >
      <p className="flex items-start gap-2 text-body font-medium">
        <CircleAlert aria-hidden="true" className="size-4 shrink-0 translate-y-1" />
        <span data-testid="error-message">{error.message}</span>
      </p>
      <pre
        data-testid="error-details"
        className="m-0 whitespace-pre-wrap rounded-control border border-border bg-surface p-3 font-mono text-note text-text"
      >
        {detailLines(error).join("\n")}
      </pre>
      <div className="flex items-center gap-3">
        {/* §4: buttons are words, so no icon here. */}
        <Button variant="neutral" onClick={() => void copy()}>
          Copy details
        </Button>
        <span aria-live="polite" className="text-note text-text">
          {copied === "yes" ? "Copied." : copied === "failed" ? "Couldn't copy. Select the details and copy them." : ""}
        </span>
      </div>
    </div>
  );
}
