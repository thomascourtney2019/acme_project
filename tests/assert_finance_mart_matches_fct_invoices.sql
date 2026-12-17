-- The finance mart should hold exactly the same invoices and amounts as fct_invoices.
-- If the join to dim_customers ever duplicated or dropped an invoice, the counts or totals
-- would differ and this query would return a row.
select
    facts.invoice_count as fct_invoice_count,
    mart.invoice_count as mart_invoice_count,
    facts.amount as fct_amount,
    mart.amount as mart_amount
from (
    select count(*) as invoice_count, coalesce(sum(invoice_amount), 0) as amount
    from {{ ref('fct_invoices') }}
) as facts
cross join (
    select count(*) as invoice_count, coalesce(sum(invoice_amount), 0) as amount
    from {{ ref('mart_finance_revenue') }}
) as mart
where facts.invoice_count <> mart.invoice_count
    or facts.amount <> mart.amount
