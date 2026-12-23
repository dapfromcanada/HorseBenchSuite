/**
 * Slice 5.10: the yellow box after Invite or Turn back on takes the shop past its plan's people
 * limit ("You now have 11 people; your plan covers 10. We'll contact you about your plan."). The
 * save went through; this only tells the admin (GUI_Standards.md: warning colours).
 */
export function OverPlanBox({ words, testId }: { words: string; testId: string }) {
  return (
    <div role="status" data-testid={testId} className="rounded-control bg-warning-bg p-4 text-body text-warning-text">
      {words}
    </div>
  );
}
