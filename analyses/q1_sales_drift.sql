-- "Chris's copy-pasted SQL": four reasonable answers to "What were Q1 sales?"
-- Same data, same quarter, four numbers. Run:  dbt show --select q1_sales_drift
-- (analysis, not a model: nothing is built.) Re-run before the demo; the comments
-- are the seed-data results.
select '1. everything invoiced, voids included' as variant, sum(invoice_amount) as q1_sales   -- 58,800
from {{ ref('stg_neon__invoices') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'
union all
select '2. paid + open, void excluded (governed)', sum(recognized_revenue)                  -- 57,300
from {{ ref('mart_finance_revenue') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'
union all
select '3. net of refunds', sum(recognized_revenue) - sum(refund_amount)                      -- 55,500
from {{ ref('mart_finance_revenue') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'
union all
select '4. "Q1" as a fiscal quarter from February', sum(recognized_revenue)                  -- 82,700
from {{ ref('mart_finance_revenue') }}
where invoice_date >= '2026-02-01' and invoice_date < '2026-05-01'
order by 1
