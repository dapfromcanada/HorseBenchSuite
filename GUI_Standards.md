# GUI_Standards.md: how every screen is built

Claude reads this before touching any screen. The goal: every screen looks and behaves the
same way, so users learn the app once.

**The worst GUI bug is one that misleads.** A status shown in the wrong colour, a number in the
wrong unit, or a "saved" message when nothing saved. When in doubt, show the error.

---

## 1. Stack

- React + TypeScript + Vite, one web app for office, tablet and phone.
- Tailwind CSS for styling. shadcn/ui components (built on Radix) live in `src/components/ui/`.
  They are our code: we change them there, once, for the whole app.
- Our own composite components (status badge, proposal card, page headers) live in
  `src/components/app/`.

## 2. Tokens: the only source of looks

All colours, spacing, corner radius and font sizes come from `src/styles/tokens.css`.

- **Colours are named by meaning, not by look:** `background`, `surface`, `text`, `text-muted`,
  `border`, `primary`, `danger`, `warning`, `success`, `info`. Dark mode uses the same names.
- **Spacing steps:** 4, 8, 12, 16, 24, 32, 48 px. Nothing in between.
- **Font sizes:** 12 (small notes), 14 (body), 16 (emphasis), 20 (section title), 24 (page title).
- **Never** a raw colour (`#3a7`, `bg-[#...]`) or a one-off size (`text-[13px]`, `mt-[7px]`) in a
  component. A lint rule fails the build if one appears.
- Need something the tokens don't have? Add it to the tokens file first, with a reason in
  `docs/DECISIONS.md`. Never inline it.

## 3. Page layouts: only four

Every screen uses one of these. A new layout needs the user's OK and a line in `docs/DECISIONS.md`.

| Layout | Used for | Shape |
| --- | --- | --- |
| List page | Jobs, customers, parts, people | Title and main action at top right, filter row, table, paging |
| Detail page | One job, one customer, one machine | Title with status badge, tabs, side panel for key facts |
| Form | Create or edit | Labels above fields, required fields marked, Cancel and Save at bottom right |
| Dashboard | Overview screens | Row of number cards, then charts and short lists |

## 4. Components: reuse, never rebuild

- Use what is in `ui/` and `app/`. Never make a one-off button, table or dialog on a page.
- A new component goes in `app/`, gets a Storybook story (light and dark), then can be used.
- **One way to do each thing:**
  - Status: the `StatusBadge` component. Colour plus icon plus word, never colour alone.
  - Errors: one error dialog with a plain message, details, and a Copy details button.
  - Confirm before delete: one confirm dialog that names the thing being deleted.
  - Agent proposals: the `ProposalCard`. It says what the agent proposes, why, and gives
    Approve, Edit and Reject. Every choice is logged.
  - Offline and sync: one banner on tablets showing offline status and unsynced jobs.

## 5. Words

- Sentence case everywhere ("Add part", not "Add Part").
- Buttons start with a verb and name the thing: "Save job", "Add part", "Approve order".
- The same action always uses the same word: Save, Cancel, Delete, Archive, Approve, Reject.
  Never "Submit" in one place and "Save" in another.
- Plain words, Grade 8 level. Error messages say what happened and what to do next.
- Dates shown as "Nov 30, 2026"; files and exports use 2026-11-30. Times follow the client's
  setting. Units always in table headers ("Run time (h)").

## 6. Tables

- Column order: name or ID first, status second, dates, numbers, actions last.
- Numbers right-aligned; text left-aligned.
- Every table has an empty state ("No jobs yet. Add your first job."), a loading state and an
  error state.
- Header stays visible when scrolling.

## 7. Forms

- Check each field when the user leaves it, and again on Save.
- Error text sits under the field, in plain words.
- Save is disabled while saving and shows progress. "Saved" appears only after the database
  confirms it.
- Leaving a form with unsaved changes asks first.

## 8. Tablets and touch

- Touch targets at least 44 px.
- Field screens use the same components, in a larger layout set by the tablet setting.
- Sync status is always visible on field screens.

## 9. Accessibility

- Every input has a label. Visible focus outline for keyboard users.
- Text contrast meets WCAG AA in light and dark mode.
- Status is never shown by colour alone.

## 10. Testing (every change to a screen)

1. Run the component catalog (Storybook) and check the changed component in light and dark.
2. Run the screenshot tests (Playwright). They compare each layout and key screen to its approved
   image. A difference fails the test.
3. If the change is wanted, update the approved image on purpose and say so in the report. Never
   update images just to make tests pass.
4. Report in about three lines: what changed, which screens were checked, test results.

## 11. Checklist before saying a screen is done

- [ ] Uses one of the four layouts
- [ ] Only tokens; no raw colours or sizes (lint passes)
- [ ] Only shared components; any new one has a story
- [ ] Words follow section 5
- [ ] Empty, loading and error states present
- [ ] Works in light and dark, desktop and tablet
- [ ] Screenshot tests pass
