-- The total invoice amount in fct_invoices should match staging exactly.
-- If a join ever duplicates or drops invoices, the totals differ and this returns a row.
select
    staged.amount as staged_amount,
    fact.amount as fact_amount
from (select coalesce(sum(invoice_amount), 0) as amount from {{ ref('stg_neon__invoices') }}) as staged
cross join (select coalesce(sum(invoice_amount), 0) as amount from {{ ref('fct_invoices') }}) as fact
where staged.amount <> fact.amount
