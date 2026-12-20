# Spec draft, Phase 5 slice 5.1: roles and switches

Draft for Derek, 2026-12-19. From the approved Phase 5 proposal
(`oversight/PHASE5_PROPOSAL_2026-12-19.md`). Nothing is built. When Derek approves it, the overseer
copies each part into its module's `SPEC.md` with a dated line, and the sessions build it.

## Goal, in one sentence

Each person keeps a basic role (admin, office, tech), and an admin can turn single permissions on
or off for one person, so a tech can buy parts or an office person can be kept out of billing,
without changing what anyone else can do.

## The promise that keeps this safe

**With nobody's switches touched, everyone can do exactly what they can today.** The built-in
defaults copy today's rules, so every existing test passes unchanged. Only a switch an admin
flips changes anything.

## The permission list (fixed; an unknown name is an error, never a yes)

| Permission | What it lets a person do | Admin | Office | Tech |
| --- | --- | --- | --- | --- |
| `customers` | Add and change customers, sites, equipment; import | on | on | off |
| `jobs` | Add and change jobs and job types; mark someone else's job done | on | on | off |
| `schedule` | Assign people, move and recall work | on | on | off |
| `stock` | Receive stock, count stock, put parts on any job | on | on | off |
| `billing` | Invoices and payments: make, approve, void, record paid | on | on | off |
| `certifications` | Record other people's certifications (never your own: unchanged) | on | on | off |
| `see_others_time` | Read other people's time entries | on | on | off |
| `see_sale_prices` | See part sale prices | on | on | shop setting (today's "Techs can see part prices") |
| `see_cost` | See part cost | on | on | off |
| `ai_approve` | Approve or skip AI suggestions | on | on | off |

Later slices add their own permissions the same way: `plan_work_orders` and `see_all_work_orders`
(5.2), `own_parts` (5.3), `quotes` and `approve_quotes` (5.5), `buy` (5.7).

**Stays admin only, never a switch:** roles, switches, inviting and turning people off, the
menu for others, money and AI settings, AI usage for everyone. An admin always has every
permission, so a shop can never lock itself out.

## Three layers, first match wins

1. **The person's switch:** on, off, or "use the default".
2. **The shop's default for the role:** an admin may change it, for example "techs see sale prices".
3. **The built-in default:** the table above.

## Database (foundation)

- `foundation_permissions`: the fixed list (code, plain label, built-in office and tech defaults). Filled by migration only.
- `client_role_permissions` (client_id, role, permission, on): shop defaults.
- `person_permissions` (client_id, user_id, permission, on): one person's switches.
- `foundation_caller_can(permission)`: true or false for the signed-in person. It's false for a tech without it, for anyone inactive or in an inactive business, for nobody signed in, and for the service key. An unknown permission name raises an error.
- `foundation_set_person_permission(user_id, permission, on or null)` and `foundation_set_role_permission(role, permission, on or null)`: admin only, own business only. Each change goes in the audit log with who and when.
- Both new tables join the isolation test.
- `foundation_caller_is_office()` keeps working until every module has switched over.

**Then each module switches over in its own commit, as in B7:** its "is office?" wrapper (`customers_require_changer`, the jobs, scheduling, inventory, money and people office checks, and ai's approve check) asks `foundation_caller_can('<permission>')` instead. Its old tests stay unchanged and passing, and new tests run both ways. Inventory's "Techs can see part prices" setting becomes the shop default for `see_sale_prices`, with the same value.

## Screens

| Screen | Module | What it does |
| --- | --- | --- |
| Person page, Permissions tab | people | Each permission: its plain label and three choices: Default (shows on or off), On, Off. Only an admin can change it; others see it read-only. Saving shows "Saved. Sam can now receive stock." |
| Settings, Permissions | foundation (shell route) | The shop defaults: one column per role, office and tech. Admin only |
| People, Invite person | people | Name, email, role. Past the plan's people limit it refuses: "Your plan allows 10 people. Contact us to add more." |
| Person page actions | people | Change role, Turn off, Turn back on, Send invite again. Admin only. Turning off someone with scheduled work is allowed; that work shows as a problem (today's behaviour) |

## Tests: how "done" is checked

| Test | Passes when |
| --- | --- |
| Defaults copy today | With no switches set, every existing pgTAP, Playwright, probe and known-answer test passes unchanged |
| Each permission both ways, in each module | A tech with the permission on is allowed; an office person with it off is refused, at the database, with a plain sentence |
| First match wins | A person's switch beats the shop default, which beats the built-in default |
| Admin always | An admin is allowed every permission, whatever the switches say; an admin can't switch off their own admin |
| Refusals | An unknown permission name errors; inactive people, nobody signed in and the service key get false |
| Only admins switch | Office and tech can't set switches or shop defaults; every change has an audit row |
| Client wall | Other Shop's admin can't read or set Grand River's switches; isolation covers both new tables |
| Invite limit | One under the limit is allowed; at the limit it's refused |
| No private copies | The overseer's check finds no module asking for a role or `is_office` where a permission belongs |
| Screens | Permissions tab, Settings Permissions and Invite in light and dark, desktop, tablet and phone; screenshots approved |

## Fake shop

Seed one switch so the known-answer test shows it working: Mei Chen (tech) has `stock` on and (changed from Tom by Derek 2026-12-20: Tom is in many older tests that assume no switches)
receives a delivery. This adds one known-answer step, with a note saying why.

## Build order

1. foundation: the tables, `foundation_caller_can`, the set functions, tests, isolation.
2. people: Permissions tab, Invite, Person page actions; shell: the Settings route and images.
3. One module per commit switches over: customers, jobs, scheduling, inventory, money, people, ai.
4. shell: seed and the known-answer step.

## Open question

None. The proposal's small points are used as approved (invite limit refuses; turning off is allowed).
