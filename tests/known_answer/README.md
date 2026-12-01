# Known-answer test

The end-to-end test on the fake test shop (see `/docs/PLAN.md`):
sign up -> create job -> schedule to a certified tech -> check out -> work offline -> check in
-> invoice. Expected results are stored here as files; the runner compares every run to them.
Built in Phase 0 with stub modules.
