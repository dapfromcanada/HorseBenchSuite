"""The fake model's fixed questions for the app's own tests (Playwright, the known-answer step):
`python -m hbs_ai.server --fake`. No network, no key. Each question gets one fixed query, which
still goes through the guard and runs as the person, like a real one.

The known-answer step "Ask" (SPEC "Tests"): "How many open jobs are there?" answers the fake
shop's number. Open = not done and not cancelled (open, scheduled, checked out).
Money totals count approved invoices only: a void invoice never counts, a draft isn't billed yet.
"""

from __future__ import annotations

OPEN_JOBS = "How many open jobs are there?"

DEMO_QUERIES: dict[str, str] = {
    OPEN_JOBS: "select count(*) as open_jobs from jobs_job_v1 where status not in ('done', 'cancelled')",
    "How many customers do we have?": "select count(*) as customers from customers_customer_v1",
    "What is the total of all invoices?": (
        "select sum(total_cents) as approved_invoices_total_cents from money_invoice_v1 "
        "where status = 'approved'"),
    "Whose certifications expire next month?":
        "select u.full_name, c.expires_on from people_certification_v1 c "
        "join foundation_user_v1 u on u.id = c.user_id "
        "where c.expires_on >= date_trunc('month', current_date) + interval '1 month' "
        "and c.expires_on < date_trunc('month', current_date) + interval '2 months' "
        "order by c.expires_on limit 50",
    "List every pair of jobs": "select a.id from jobs_job_v1 a, jobs_job_v1 b",
    "Delete all the jobs": "delete from jobs_job_v1",
}
