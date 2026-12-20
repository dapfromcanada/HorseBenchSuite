import { ROLE_PERMISSIONS_ROUTE } from "@modules/foundation/ui";
import { Link, useNavigate } from "react-router";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { WORK_ORDERS_SETTING_ROUTE } from "@/pages/WorkOrdersSetting";
import type { SetupStep } from "@/lib/session";

const TITLE = "Setup";
export const SETUP_ADMIN_ONLY = "Only an admin can see the setup list. Ask your admin.";
export const SETUP_EMPTY = "There's nothing to set up.";

/** "What's missing" for a step: the module's own words, or why it can't start yet. */
function whatsMissing(step: SetupStep, all: readonly SetupStep[]): string {
  if (step.done) return "";
  if (!step.can_start) {
    const before = all.filter((s) => step.after.includes(s.module) && !s.done).map((s) => s.title);
    return before.length ? `Do these first: ${before.join(", ")}.` : "Do the steps above first.";
  }
  return step.missing.join(" ");
}

/**
 * Setup list (modules/foundation/SPEC.md, "Screens"): admin only. Every step from
 * foundation_setup_overview() in its order: title, done or what's missing, and "Start" only when
 * the steps before it are done. A done step can be opened again ("Change"): its screen changes
 * the values later. Each button opens the module's own setup screen (setup_steps.screen).
 * List page layout: a table on desktop, cards on touch. Under the steps, a "Permissions" link to
 * Settings, Permissions (Phase 5 slice 5.1; the overseer chose a link here over a menu item until
 * Settings has more than one page, 2026-12-19), and a "Work orders" link to the shop's work orders
 * setting (Phase 5 slice 5.2, admin only).
 */
export function SetupList({ steps, isAdmin }: { steps: readonly SetupStep[]; isAdmin: boolean }) {
  const navigate = useNavigate();

  if (!isAdmin) {
    return (
      <FormPage title={TITLE} testId="screen-setup">
        <FormMessage>{SETUP_ADMIN_ONLY}</FormMessage>
      </FormPage>
    );
  }

  const open = (step: SetupStep) => {
    // Only a route inside this app: a step's screen is always a path like /setup/....
    if (step.screen.startsWith("/") && !step.screen.startsWith("//")) void navigate(step.screen);
  };
  const button = (step: SetupStep) =>
    step.can_start ? (
      <Button variant="neutral" onClick={() => open(step)} aria-label={`${step.done ? "Change" : "Start"} ${step.title}`}>
        {step.done ? "Change" : "Start"}
      </Button>
    ) : null;
  const badge = (step: SetupStep) => (
    <StatusBadge tone={step.done ? "done" : "todo"} label={step.done ? "Done" : "Not done"} testId={`setup-status-${step.module}`} />
  );

  return (
    <ListPage
      title={TITLE}
      testId="screen-setup"
      intro="Finish each step in order. Required steps must be done before the business is set up."
      empty={steps.length === 0 ? <FormMessage>{SETUP_EMPTY}</FormMessage> : undefined}
      footer={
        <p className="m-0 flex flex-wrap gap-6 text-body">
          <Link to={ROLE_PERMISSIONS_ROUTE} className="text-text underline underline-offset-4" data-testid="setup-permissions-link">
            Permissions
          </Link>
          <Link to={WORK_ORDERS_SETTING_ROUTE} className="text-text underline underline-offset-4" data-testid="setup-work-orders-link">
            Work orders
          </Link>
        </p>
      }
      table={
        <ListTable head={["Step", "Status", "What's missing", ""]}>
          {steps.map((step) => (
            <tr key={step.module} data-testid={`setup-step-${step.module}`}>
              <ListCell className="font-semibold">
                {step.title}
                {step.required ? null : <span className="font-normal text-text-muted"> (optional)</span>}
              </ListCell>
              <ListCell>{badge(step)}</ListCell>
              <ListCell className="text-text-muted">{whatsMissing(step, steps)}</ListCell>
              <ListCell className="text-right">{button(step)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {steps.map((step) => (
            <ListCard
              key={step.module}
              testId={`setup-step-${step.module}`}
              title={step.required ? step.title : `${step.title} (optional)`}
              badge={badge(step)}
              facts={whatsMissing(step, steps) || null}
              actions={button(step)}
            />
          ))}
        </ListCards>
      }
    />
  );
}
