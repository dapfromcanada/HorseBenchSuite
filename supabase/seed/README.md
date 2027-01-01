# The fake test shop

One made-up small business used by every test and the end-to-end known-answer test: a few
staff with different certifications (one expiring soon), customers with sites and equipment,
parts in stock, and a year of jobs. Plus a second client, so the isolation test has someone
to fail to see. Built in Phase 0. Changing its expected results needs a note saying why.
What it holds: `modules/foundation/SPEC.md`, "The fake test shop".

## Load it

```
npx supabase db reset                  migrations, then seed.sql and data.sql
python tools/set_test_passwords.py     give every .test user HBS_TEST_PASSWORD from .env
python tools/set_local_directory.py    the directory rows hosted sign-in needs (see below)
python tools/check_seed.py             check the database and the data files
```

- `seed.sql`: both clients and their 10 people (Supabase Auth users and `users` rows), with
  fixed ids. Loaded by `db reset` (`supabase/config.jsonc`, `db.seed.sql_paths`). The auth users
  get **no usable password**: passwords never go in Git. Copy `.env.example` to `.env` and set
  `HBS_TEST_PASSWORD` (10 characters or more) before running `set_test_passwords.py`.
- `data.sql` (**generated**, never edit): the data files whose tables exist now, loaded after
  `seed.sql`: people's settings (one per shop), certification kinds and certifications (`data/certifications.json`)
  and customers' customers, sites and equipment (`data/customers.json`). Made by
  `python tools/make_seed_data_sql.py`; `check_seed.py` fails if it is out of date, and checks
  the rows (8 kinds, 16 certifications with Tom's Lockout/tagout expiring on the seed day + 7;
  6 customers, 8 sites, 17 machines, each machine at its named site; 2 people_settings rows,
  both tracking certifications), and jobs' job types and jobs (`data/job_types.json`,
  `data/jobs.json`: 10 job types with their certifications, 365 jobs with their numbers and
  statuses; Grand River's next number 1361, Other Shop's 1006).
- `data/`: the rest of the shop. See `data/README.md`.
  `data/jobs.json` is made by `python tools/make_fake_jobs.py` (fixed random seed).

- **Directory rows** (hosted-mode sign-in): the default address, both clients and all 10 logins,
  written by `tools/set_local_directory.py` through `backoffice_directory_write`. Not in
  `seed.sql`: every row holds the local public key, which must not go in Git (finding #36).
  `check_seed.py` checks them.

- `seed.sql` also fills in both businesses' details (so their "Business details" setup step is
  done) and turns on their modules: the core ones for both, plus `inventory`, `reports`, `ai`,
  `manufacturing` and `stations` for Grand River, and `manuals` for both. `data/manufacturing.json`: Grand River's Pump cart PC-1 (6 parts,
  2 products, 3 steps, orders 5001 planned and 5002 started; slice 6.3). `data/stations.json`
  (slice 6.2): both shops' stations, one made-up test device key each (only its hash is stored),
  badges and one scan each (Stations off for Other Shop: its rows are for the isolation test).
  `check_seed.py` checks them.
