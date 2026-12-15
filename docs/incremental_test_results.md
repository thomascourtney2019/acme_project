# Incremental and freshness changes: test results

Tested on 2026-12-15 with dbt Core 1.11 on a DuckDB copy of this project, with a simulated Fivetran sync
(changed rows re-stamped, deleted rows flagged `_fivetran_deleted`). **Not yet run on Snowflake, in the
Fivetran Transformations job, or on dbt 2.0 (Fusion).** Rehearse there before the demo.

## Scenario run: each part of `seed/neon_incremental_batch.sql`, then sync, then `dbt build`

All 81 steps (12 models, 69 tests) passed after every part.

| Part | Change in Neon | `mart_finance_revenue` rows written | `fct_subscriptions` rows written |
|---|---|---|---|
| (baseline) | Initial load | 521 | 60 |
| A | 1 campaign, 6 customers, 6 subscriptions, 6 invoices, 4 payments | 6 | 6 |
| B | Oldest open invoice paid, with a payment | 1 | 0 |
| C | Customer 1002 upgraded to enterprise | 10 (that customer's invoices) | 1 |
| D | Customer 1003 churned | 9 (that customer's invoices) | 1 |
| E | Refund on an invoice whose own row did not change | 1 | 0 |
| F | Customer 1007 moved to another campaign | 11 (that customer's invoices) | 0 |
| G1 | One payment deleted | 1 | 0 |
| G2 | One invoice deleted | 1 removed | 0 |

After all parts, a `--full-refresh` rebuild of both models matched the incrementally maintained tables
exactly (0 rows differ in either direction). The same result held with `incremental_lookback_hours` set to 0.

## Other checks

| Check | Result |
|---|---|
| Migration: old models built first, new models run on the old tables with **no** `--full-refresh` | Passed (81 of 81). New columns back-filled and the result equalled a full rebuild |
| Schema change (`seed/neon_schema_change.sql`: 2 new columns, 1 new table) | `dbt build` unchanged and passing. New columns and table landed in raw only |
| Per-table freshness | Parsed and applied per table (`invoices`, `payments` warned at the 12 hour limit in the test) |
| Naive design A: watermark on the invoices table only, then a refund arrives | `assert_payments_reconcile_to_finance_mart` **failed**, as intended |
| Naive design B: no customer or campaign signal, then a customer is re-attributed | `assert_revenue_attribution_matches_customers` **failed** (11 invoices), as intended |
| Full design, same changes | Passed |

## What this does not show
- Speed or credit savings. The demo data is 521 invoices. The saving is rows read and written, not seconds.
- Behaviour on Snowflake. `dateadd`, `is distinct from` and `adapter.get_columns_in_relation` are standard there, but unrun.
