"""The fake model's fixed questions for the app's own tests (Playwright, the known-answer step):
`python -m hbs_ai.server --fake`. No network, no key. Each question gets one fixed query, which
still goes through the guard and runs as the person, like a real one.

The known-answer step "Ask" (SPEC "Tests"): "How many open jobs are there?" answers the fake
shop's number. Open = not done and not cancelled (open, scheduled, checked out).
Money totals count approved invoices only: a void invoice never counts, a draft isn't billed yet.
Part costs count each part once, though inventory_item_v1 has a row for each place it's kept.
"""

from __future__ import annotations

OPEN_JOBS = "How many open jobs are there?"

DEMO_QUERIES: dict[str, str] = {
    OPEN_JOBS: "select count(*) as open_jobs from jobs_job_v1 where status not in ('done', 'cancelled')",
    "How many customers do we have?": "select count(*) as customers from customers_customer_v1",
    "What is the total of all invoices?": (
        "select sum(total_cents) as approved_invoices_total_cents from money_invoice_v1 "
        "where status = 'approved'"),
    "What do our parts cost?": (
        "with parts as (select distinct id, cost_cents, price_cents from inventory_item_v1) "
        "select sum(cost_cents) as parts_cost_cents, sum(price_cents) as parts_price_cents from parts"),
    "Whose certifications expire next month?":
        "select u.full_name, c.expires_on from people_certification_v1 c "
        "join foundation_user_v1 u on u.id = c.user_id "
        "where c.expires_on >= date_trunc('month', current_date) + interval '1 month' "
        "and c.expires_on < date_trunc('month', current_date) + interval '2 months' "
        "order by c.expires_on limit 50",
    "List every pair of jobs": "select a.id from jobs_job_v1 a, jobs_job_v1 b",
    "Delete all the jobs": "delete from jobs_job_v1",
}

# Ask the manuals: question -> (answer, manual title, page). Answered only when the search found that
# page, so the known answer still depends on manuals' own search and its sample manual.
TORQUE = "What torque for the GR-200 head bolts?"
GR200_TITLE = "Grand River Shop Compressor GR-200 Service Manual"
DEMO_MANUAL_ANSWERS: dict[str, tuple[str, str, int]] = {
    TORQUE: ("Torque the head bolts to 35 ft-lb.", GR200_TITLE, 2),
}
