-- Four reasonable ways to answer "what were Q1 sales?", written the way four
-- different people might write them. Same data, same quarter, four different numbers.
-- This is the problem the semantic layer solves.
--
-- To run it:  dbt show --select q1_sales_drift
-- It is an analysis, so nothing gets built in the warehouse.
-- The numbers in the comments are the results on the demo data.

-- 1. Add up every invoice, including voided ones
select '1. everything invoiced, voids included' as variant, sum(invoice_amount) as q1_sales   -- 58,800
from {{ ref('fct_invoices') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'

union all

-- 2. Paid and open invoices only. This is the governed definition (the sales metric).
select '2. paid + open, void excluded (governed)', sum(case when invoice_status in ('paid', 'open') then invoice_amount else 0 end)   -- 57,300
from {{ ref('fct_invoices') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'

union all

-- 3. The same as 2, then take refunds off
select '3. net of refunds', sum(case when invoice_status in ('paid', 'open') then invoice_amount else 0 end) - sum(refund_amount)   -- 55,500
from {{ ref('fct_invoices') }}
where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'

union all

-- 4. Someone whose "Q1" is a fiscal quarter starting in February
select '4. "Q1" as a fiscal quarter from February', sum(case when invoice_status in ('paid', 'open') then invoice_amount else 0 end)   -- 82,700
from {{ ref('fct_invoices') }}
where invoice_date >= '2026-02-01' and invoice_date < '2026-05-01'

order by 1
