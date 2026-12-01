# SPEC: <name>, Phase <n>

**Status:** draft | approved by Derek <date> · **Phase:** <n> · **Depends on:** <modules>

SPEC.md says **what to build and how it's tested**. MODULE.md says **what is actually built
now**. The overseer compares the two. A spec changes only when Derek decides; record the change
under "Changes" with the date and why.

## Goal, in one sentence

## Decisions this spec is built on

| Decision | Why | Where it's recorded |
| --- | --- | --- |

## In scope / not in scope

**In:**

**Not in (and where it goes instead):**

## Tables

| Table | What one row is | Columns (type, rule) | Client data? |
| --- | --- | --- | --- |

## Functions and views offered to other modules

| Name | Inputs | Returns or does | Who will use it |
| --- | --- | --- | --- |

## Rules to enforce

Each rule: what must be blocked, and the message the user sees.

| Rule | Blocked case | Message |
| --- | --- | --- |

## Screens

| Screen | Layout (list, detail, form, dashboard) | What it must do |
| --- | --- | --- |

## Setup step (onboarding, `docs/CONTRACTS.md` §9)

**Required?** yes / no · **After:** <modules whose setup must come first> · **Add-on:** yes / no

| What the owner enters or imports | Saved in | Missing means (blocked feature and its message) |
| --- | --- | --- |

`<name>_setup_status()` says "done" when: <the exact condition>.

## Tests: how "done" is checked

Every rule above has at least one test that tries to break it. The setup check is tested too:
"not done" for a brand-new client, "done" for the fake test shop.

| Test | File | Passes when |
| --- | --- | --- |

## Done when

- [ ] 

## Open questions for Derek

1. 

## Changes

- <date>: first draft
