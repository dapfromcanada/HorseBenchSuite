import { useCallback } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { Button } from "@/components/ui/button";
import { loadUsage, loadUsageByPerson, useLoad, useMe, type PersonUsage, type Usage } from "./data";
import { aiPaths } from "./paths";
import { allowanceLine, canSeeUsage, dollars, WORDS } from "./rules";

const SCREEN = "Usage";

/**
 * The admin's Usage view, inside Ask (modules/ai/SPEC.md "Screens"; List layout, read only):
 * this month per person, questions and cost; the allowance, what's used and when it resets.
 * Anyone else: "Only an admin can see the usage." (the database gives them no rows anyway).
 */
export function UsagePage() {
  const navigate = useNavigate();
  const { role } = useMe();
  const admin = canSeeUsage(role);
  const load = useCallback(
    async (): Promise<{ usage: Usage | null; people: PersonUsage[] }> =>
      admin ? { usage: await loadUsage(), people: await loadUsageByPerson() } : { usage: null, people: [] },
    [admin],
  );
  const { state } = useLoad(load, "AI-USAGE-VIEW", SCREEN);
  const back = (
    <Button variant="neutral" onClick={() => void navigate(aiPaths.ask)}>
      {WORDS.back}
    </Button>
  );

  if (!admin) {
    return (
      <FormPage title={WORDS.usageTitle} testId="screen-ai-usage" actions={back}>
        <FormMessage>{WORDS.usageAdminOnly}</FormMessage>
      </FormPage>
    );
  }
  if (state.status === "loading") {
    return <ListPage title={WORDS.usageTitle} testId="screen-ai-usage" actions={back} table={null} cards={null} empty={<span />} />;
  }
  if (state.status === "failed") {
    return (
      <ListPage title={WORDS.usageTitle} testId="screen-ai-usage" actions={back} table={null} cards={null} empty={<ErrorBox error={state.error} />} />
    );
  }
  const { usage, people } = state.data;
  return (
    <ListPage
      title={WORDS.usageTitle}
      testId="screen-ai-usage"
      actions={back}
      intro={usage ? allowanceLine(usage.allowance_cents, usage.used_cents, usage.resets_on) : undefined}
      empty={people.length === 0 ? <p className="m-0 text-body text-text-muted">{WORDS.usageEmpty}</p> : undefined}
      table={
        <ListTable head={[WORDS.colPerson, WORDS.colQuestions, WORDS.colCost]}>
          {people.map((p) => (
            <tr key={p.user_id} data-testid={`ai-usage-${p.user_id}`}>
              <ListCell className="font-semibold">{p.full_name}</ListCell>
              <ListCell className="text-right">{p.questions}</ListCell>
              <ListCell className="text-right">{dollars(p.cost_cents)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {people.map((p) => (
            <ListCard
              key={p.user_id}
              testId={`ai-usage-${p.user_id}`}
              title={p.full_name}
              facts={`${WORDS.colQuestions}: ${p.questions} · ${dollars(p.cost_cents)}`}
            />
          ))}
        </ListCards>
      }
    />
  );
}
