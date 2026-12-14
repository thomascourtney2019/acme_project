-- Fails if the revenue mart drops or duplicates revenue (fan-out guard).
with source_total as (

    select coalesce(sum(invoice_amount), 0) as amount
    from {{ ref('stg_neon__invoices') }}
    where invoice_status in ('paid', 'open')

),

fact_total as (

    select coalesce(sum(recognized_revenue), 0) as amount
    from {{ ref('mart_finance_revenue') }}

)

select
    source_total.amount as source_amount,
    fact_total.amount as fact_amount
from source_total
cross join fact_total
where source_total.amount <> fact_total.amount
