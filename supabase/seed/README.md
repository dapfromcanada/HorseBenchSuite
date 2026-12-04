# The fake test shop

One made-up small business used by every test and the end-to-end known-answer test: a few
staff with different certifications (one expiring soon), customers with sites and equipment,
parts in stock, and a year of jobs. Plus a second client, so the isolation test has someone
to fail to see. Built in Phase 0. Changing its expected results needs a note saying why.
What it holds: `modules/foundation/SPEC.md`, "The fake test shop".

## Load it

```
npx supabase db reset                  migrations, then seed.sql
python tools/set_test_passwords.py     give every .test user HBS_TEST_PASSWORD from .env
python tools/set_local_directory.py    the directory rows hosted sign-in needs (see below)
python tools/check_seed.py             check the database and the data files
```

- `seed.sql`: both clients and their 10 people (Supabase Auth users and `users` rows), with
  fixed ids. Loaded by `db reset` (`supabase/config.jsonc`, `db.seed.sql_paths`). The auth users
  get **no usable password**: passwords never go in Git. Copy `.env.example` to `.env` and set
  `HBS_TEST_PASSWORD` (10 characters or more) before running `set_test_passwords.py`.
- `data/`: the rest of the shop, for tables that don't exist yet. See `data/README.md`.
  `data/jobs.json` is made by `python tools/make_fake_jobs.py` (fixed random seed).

- **Directory rows** (hosted-mode sign-in): the default address, both clients and all 10 logins,
  written by `tools/set_local_directory.py` through `backoffice_directory_write`. Not in
  `seed.sql`: every row holds the local public key, which must not go in Git (finding #36).
  `check_seed.py` checks them.

- `seed.sql` also fills in both businesses' details (so their "Business details" setup step is
  done) and turns on their modules: the core ones for both, plus `inventory` and `reports` for
  Grand River. `check_seed.py` checks both.
