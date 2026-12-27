/**
 * Cancelling an invite removes the person, so their page (Back, or an old link) finds no one. While
 * the app stays open it remembers whose invite this admin cancelled, so the page can say that
 * instead of "This person isn't in your business." (exploratory pass 2026-12-27, #20). Kept per
 * signed-in person, in memory only: after a reload it's the general sentence again.
 */
const cancelled = new Set<string>();
const key = (meId: string, personId: string) => `${meId} ${personId}`;

export function noteCancelledInvite(meId: string, personId: string): void {
  cancelled.add(key(meId, personId));
}

/** What a page about someone who isn't there says. */
export function missingPersonWords(meId: string | null | undefined, personId: string): string {
  return meId && cancelled.has(key(meId, personId)) ? "This invite was cancelled." : "This person isn't in your business.";
}
