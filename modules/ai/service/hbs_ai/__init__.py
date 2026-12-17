"""The ai service (modules/ai/SPEC.md): "Ask about your shop", our side, Python.

Modules:
  settings  the service's settings, from its environment only (keys never in code or Git)
  guard     the query guard: one SELECT over the clean views in ai_catalog, or refused
  models    the model: Claude (real, needs the key) and FakeModel (tests: no network, no key)
  supabase  calls to the database API, as the person (their token) or as our side
  ask       one question, start to end: check, model, guard, run as the person, answer, log
  server    a small HTTP front for the Ask page (POST /ask)
"""
