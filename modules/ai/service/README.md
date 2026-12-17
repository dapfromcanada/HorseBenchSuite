# modules/ai/service

The AI service, our side, Python (modules/ai/SPEC.md, "Ask about your shop"). Standard library
only: nothing to install.

| File | What it does |
| --- | --- |
| `hbs_ai/settings.py` | Settings from the environment or the repo's gitignored `.env`; the model name's one place (`DEFAULT_MODEL`) |
| `hbs_ai/guard.py` | The query guard: one SELECT over the catalog's views, or refused (an allow list) |
| `hbs_ai/models.py` | `ClaudeModel` (the real one; needs the key) and `FakeModel` (tests: no network, no key) |
| `hbs_ai/supabase.py` | Database API calls, as the person (their token) or as our side |
| `hbs_ai/ask.py` | One question, start to end, logged once with its cost |
| `hbs_ai/server.py` | `POST /ask` for the Ask page |

## Settings (environment only)

See `.env.example` in this folder for the names. Put the values in the repo's `.env` (gitignored)
or the service's environment. **The AI key goes nowhere else**: not in code, Git, the database,
a log or a mail. Tests never need it.

## Run

```
cd modules/ai/service
python -m hbs_ai.server --port 8787
```

For the app's own tests only: `python -m hbs_ai.server --fake` answers the fixed questions in
`hbs_ai/fake_questions.py` (no AI, no key). It refuses to start unless `SUPABASE_URL` is on this
computer (127.0.0.1 or localhost).

## Tests

From the repo root, on a migrated and seeded local stack:

```
python -m unittest discover -s modules/ai/service/tests -v
```

`test_guard.py` and `test_fake_mode.py` need nothing; `test_ask.py` needs the local database and the test password
(`python tools/set_test_passwords.py`).
