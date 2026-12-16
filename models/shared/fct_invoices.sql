-- Core model: one row per invoice, with the money collected and refunded against it.
--
-- This model only holds the facts. It does not decide what counts as "sales".
-- That definition lives in the semantic layer (see shared_schema.yml) so it is
-- written once and reviewed once.

-- Step 1: add up payments per invoice.
-- An invoice can have several payments, so this has to be rolled up to one row
-- per invoice first. If we joined the raw payments straight to invoices we
-- would duplicate invoice rows and overstate sales.
with payments as (

    select
        invoice_id,
        sum(case when payment_status = 'succeeded' then payment_amount else 0 end) as collected_amount,
        sum(case when payment_status = 'refunded' then payment_amount else 0 end) as refund_amount
    from {{ ref('stg_neon__payments') }}
    group by invoice_id

)

-- Step 2: attach those totals to each invoice
select
    invoices.invoice_id::varchar as invoice_id,
    invoices.customer_id::varchar as customer_id,
    invoices.invoice_date::date as invoice_date,
    invoices.invoice_status::varchar as invoice_status,
    invoices.invoice_amount::number(18,2) as invoice_amount,

    -- invoices with no payments yet get zero instead of null
    coalesce(payments.collected_amount, 0)::number(18,2) as collected_amount,
    coalesce(payments.refund_amount, 0)::number(18,2) as refund_amount
from {{ ref('stg_neon__invoices') }} as invoices
left join payments
    on invoices.invoice_id = payments.invoice_id
