# Metrics cheat sheet (for the presenter, not for the agents)

Do not point either demo agent at this file. The raw agent must not read the dbt project, and
the governed agent should get its answers from the Semantic Layer only.

## The five governed metrics

| Metric | Definition (Finance) | Q1 2026 on demo data |
|---|---|---|
| sales | Paid and open invoices, void excluded. Refunds not subtracted. | 57,300 |
| refunds | Refunded payments, counted in the month of the original invoice. | not yet recorded here |
| net_revenue | sales minus refunds | not yet recorded here |
| active_customers | Customers with at least one paid or open invoice in the period. Not the is_active flag. | 29 |
| revenue_per_active_customer | sales divided by active_customers, same period | 1,975.86 |

Other verified values: sales by month 9,800 / 19,600 / 27,900. Sales by country: GB 19,300, US 28,500, DE 9,500.

## Questions with one governed answer

Use the metric name and "Q1 2026". Paste the same prompt into both governed sessions. Ask the agent to name the metric it used.

## Where a raw agent can reasonably differ

| Variant | Active customers | Revenue per customer |
|---|---|---|
| Recognized invoice in Q1 (governed) | 29 | 1,975.86 |
| Any invoice in Q1, voids included | 30 | 1,910.00 |
| is_active flag on the customer record | 55 | 1,041.82 |
| Every customer | 60 | 955.00 |
| Signed up by Mar 31 and flagged active | 28 | 2,046.43 |

Source: analyses/active_customer_drift.sql (run `dbt show --select active_customer_drift`).

## Prompts that tend to make the raw agent diverge
- "How many active customers do we have?" (no period, no mention of invoices)
- "What is our revenue per active customer?" (no period)
Test three fresh sessions before the demo and keep a recording of a run that differed.

## To fill in before Tuesday
- Net revenue and refunds for Q1: run them in the governed session and write the numbers here.
