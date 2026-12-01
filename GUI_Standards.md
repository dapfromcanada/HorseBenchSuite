# GUI_Standards.md: how every screen is built

Claude reads this before touching any screen. The goal: every screen looks and behaves the
same way, so users learn the app once.

**The worst GUI bug is one that misleads.** A status shown in the wrong colour, a number in the
wrong unit, or a "saved" message when nothing saved. When in doubt, show the error.

**Really simple, very consistent.** Nothing appears on a screen unless it's on the list in §4.
No decoration, no extra panels, no "helpful" extras. (Derek, 2026-12-01.)

---

## 1. Stack

- React + TypeScript + Vite, one web app for office, tablet and phone.
- Tailwind CSS for styling. shadcn/ui components (built on Radix) live in `src/components/ui/`.
  They are our code: we change them there, once, for the whole app.
- Our own composite components (status badge, proposal card, page headers) live in
  `src/components/app/`.

## 2. The look (decided 2026-12-01)

Approved from the sketches of the Grand River jobs list (desktop, tablet, phone):

- **Flat and plain.** Plain surfaces, thin 1px borders, no shadows, no gradients, no
  decorative images or background patterns.
- **One colour for action.** Only the main button and the selected menu item use the `primary`
  colour. Everything else is neutral (text, surface, border).
- **Status is colour plus icon plus word**, always all three, in the `StatusBadge`.
- **Lots of room.** Spacing from the token steps; never crowd a screen to fit more in.
- **Desktop shows tables; tablets and phones show the same rows as cards.**

## 3. Tokens: the only source of looks

All colours, spacing, corner radius and font sizes come from `src/styles/tokens.css`.

- **Colours are named by meaning, not by look:** `background`, `surface`, `text`, `text-muted`,
  `border`, `primary`, `on-primary`, and `success`, `warning`, `danger`, `info` (each with a
  background and a text value). Dark mode and every skin use the same names.
- **Spacing steps:** 4, 8, 12, 16, 24, 32, 48 px. Nothing in between.
- **Font sizes:** 12 (small notes), 14 (body), 16 (emphasis), 20 (section title), 24 (page title).
- **Corner radius:** 8 px for controls and badges, 12 px for cards and dialogs.
- **Never** a raw colour (`#3a7`, `bg-[#...]`) or a one-off size (`text-[13px]`, `mt-[7px]`) in a
  component. A lint rule fails the build if one appears.
- Need something the tokens don't have? Add it to the tokens file first, with a reason in
  `docs/DECISIONS.md`. Never inline it.

**Starting values** (the "Standard" skin, from the approved sketch; the tokens file starts here):

| Token | Light | Dark |
| --- | --- | --- |
| `background` | `#f6f6f4` | `#161615` |
| `surface` | `#ffffff` | `#222220` |
| `text` | `#1d1d1b` | `#ececea` |
| `text-muted` | `#6b6a66` | `#a3a29d` |
| `border` | `#e2e1dc` | `#3a3936` |
| `primary` / `on-primary` | `#1f5f99` / `#ffffff` | `#6aa8e6` / `#0e2238` |
| `success` background / text | `#e4f2dc` / `#2f5a12` | `#203315` / `#b7df92` |
| `warning` background / text | `#fbf0d6` / `#6b4407` | `#3a2b0b` / `#f3cd7a` |
| `danger` background / text | `#fbe5e5` / `#7c1d1d` | `#3d1717` / `#f5a5a5` |
| `info` background / text | `#e3eefa` / `#123f6d` | `#132a42` / `#a9cdf2` |

## 4. What may appear on a screen (the whole list)

Only these. Anything not on this list needs Derek's OK and a line in `docs/DECISIONS.md` first.

| Element | Where | Rules |
| --- | --- | --- |
| Top bar | Every screen | Business name, the user's name and role. Nothing else |
| Menu | Every screen | Side menu (desktop) or bottom bar (touch), see §6 |
| Page title | Every page | One per page |
| Main button | Most pages | **At most one per screen**, `primary` colour, verb first ("Add job") |
| Other buttons | As needed | Neutral style, verb first |
| Search and filter row | List pages | A search box and at most three filters |
| Table (desktop) or card list (touch) | List pages | §8 |
| Status badge | Lists, titles | Colour, icon and word |
| Tabs and side panel | Detail pages | Side panel on desktop only; on touch it becomes the first card |
| Form fields | Forms | Label above, §9 |
| Number cards | Dashboards | A label and one number each |
| Error box | Anywhere | §5 |
| Confirm dialog | Before deleting | Names the thing being deleted |
| Offline banner | Field screens | Offline status and unsynced jobs |
| Proposal card | Agent suggestions | What, why, Approve / Edit / Reject; every choice logged |
| Empty, loading and error states | Every list and form | Plain words; an empty state invites the first action |

**Icons** appear only in the menu, in status badges, and in the error box. Buttons are words.
No tooltips: if a thing needs explaining, its label is wrong.

## 5. Errors: always copyable

- **Every error has a "Copy details" button.** The error box says what happened and what to do
  next in plain words, then shows a details box: error code, date and time, screen, business.
  "Copy details" copies the message and the details, so the user can paste it to us.
- Field hints under a field ("Postal code looks like A1A 1A1") are the one exception. When Save
  fails, the form shows an error box with "Copy details" that lists every problem.
- Copied details never include passwords, keys, tokens or another business's data.

## 6. Screens and devices

| Screen | Menu | Main button | Lists |
| --- | --- | --- | --- |
| Desktop (mouse) | Side menu on the left | Top right of the page | Tables |
| Tablet (touch) | Bottom bar | Bottom right, in thumb reach | Cards |
| Phone | Bottom bar | Bottom right, in thumb reach | Cards |

- **Decided by touch, not by screen size.** A tablet with a keyboard and trackpad gets the
  desktop layout. Each person can override this in their settings.
- **Bottom bar: at most 5 items**; the rest go under "More", in the same order as the desktop
  menu. The menu's order and words are the same on every device.
- **Left-handed setting:** each person can mirror the touch layout so the main button sits at
  the bottom left.
- Touch targets at least 44 px.

## 7. Light, dark and skins

- **Three choices for each person: Match my computer (the default), Light, Dark.**
- **A skin is only a set of token values.** It never changes the layout or which elements appear.
  Built-in skins: **Standard**, **Shop floor** (larger text and rows, for gloves and distance),
  **High contrast**.
- **What people can change, and what's locked:**
  - An owner can set the business's brand colour (used as `primary`) and logo.
  - Each person can choose light or dark, text size, and how compact rows are.
  - **Locked for everyone:** status colours (red always means danger, green always means done),
    the layout, and the elements in §4.
  - A colour that fails the WCAG AA contrast check (§11) is refused, with a reason.

## 8. Page layouts: only four

Every screen uses one of these. A new layout needs the user's OK and a line in `docs/DECISIONS.md`.

| Layout | Used for | Shape |
| --- | --- | --- |
| List page | Jobs, customers, parts, people | Title and main button, search and filter row, table (desktop) or cards (touch), paging |
| Detail page | One job, one customer, one machine | Title with status badge, tabs, side panel for key facts (desktop) |
| Form | Create or edit | Labels above fields, required fields marked, Cancel and Save at bottom right |
| Dashboard | Overview screens | Row of number cards, then charts and short lists |

**Tables:**
- Column order: name or ID first, status second, dates, numbers, actions last.
- Numbers right-aligned; text left-aligned. Units in the header ("Total ($)", "Run time (h)").
- Header stays visible when scrolling.

**Cards (touch):** the same rows as the table: name or ID and status badge on the first line, the
most important two facts on the second. Tapping a card opens the detail page.

## 9. Components: reuse, never rebuild

- Use what is in `ui/` and `app/`. Never make a one-off button, table or dialog on a page.
- A new component goes in `app/`, gets a Storybook story (light and dark, every skin), then can
  be used.
- **One way to do each thing:** `StatusBadge` for status, the error box for errors (§5), the
  confirm dialog before deleting, `ProposalCard` for agent proposals, the offline banner for sync.

## 10. Words and forms

- Sentence case everywhere ("Add part", not "Add Part").
- Buttons start with a verb and name the thing: "Save job", "Add part", "Approve order".
- The same action always uses the same word: Save, Cancel, Delete, Archive, Approve, Reject.
  Never "Submit" in one place and "Save" in another.
- Plain words, Grade 8 level. Error messages say what happened and what to do next.
- Dates shown as "Nov 30, 2026"; files and exports use 2026-11-30. Times follow the client's
  setting.
- Forms: check each field when the user leaves it, and again on Save. Error text under the field.
  Save is disabled while saving and shows progress. "Saved" appears only after the database
  confirms it. Leaving a form with unsaved changes asks first.
- Field screens always show sync status.

## 11. Accessibility

- Every input has a label. Visible focus outline for keyboard users.
- Text contrast meets WCAG AA in light and dark mode, in every skin and every owner's brand colour.
- Status is never shown by colour alone.

## 12. Testing (every change to a screen)

1. Run the component catalog (Storybook) and check the changed component in light and dark, in
   every built-in skin.
2. Run the screenshot tests (Playwright). They compare each layout and key screen to its approved
   image, on desktop, tablet and phone. A difference fails the test.
3. If the change is wanted, update the approved image on purpose and say so in the report. Never
   update images just to make tests pass.
4. Report in about three lines: what changed, which screens were checked, test results.

## 13. Checklist before saying a screen is done

- [ ] Uses one of the four layouts
- [ ] Only elements from §4; at most one main button
- [ ] Only tokens; no raw colours or sizes (lint passes)
- [ ] Only shared components; any new one has a story
- [ ] Words follow §10
- [ ] Empty, loading and error states present; every error has "Copy details"
- [ ] Works in light and dark, every built-in skin, desktop, tablet and phone, left-handed
- [ ] Screenshot tests pass

## Changes

- 2026-12-01: the look approved by Derek from the sketches: flat and plain, one action colour,
  the list of allowed elements, copyable errors, side menu on desktop and bottom bar on touch
  (main button bottom right, left-handed setting), Match my computer / Light / Dark, skins as
  token sets with locked status colours, starting token values.
