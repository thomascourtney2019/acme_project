-- The money collected and refunded in fct_invoices should match the payments in staging.
-- Only payments that belong to a real invoice are counted on the staging side,
-- because those are the only ones fct_invoices can pick up.
with expected as (

    select
        sum(case when payments.payment_status = 'succeeded' then payments.payment_amount else 0 end) as collected_amount,
        sum(case when payments.payment_status = 'refunded' then payments.payment_amount else 0 end) as refund_amount
    from {{ ref('stg_neon__payments') }} as payments
    inner join {{ ref('stg_neon__invoices') }} as invoices
        on payments.invoice_id = invoices.invoice_id

),

actual as (

    select
        sum(collected_amount) as collected_amount,
        sum(refund_amount) as refund_amount
    from {{ ref('fct_invoices') }}

)

-- return a row only when the two sides disagree
select
    expected.collected_amount as expected_collected,
    actual.collected_amount as actual_collected,
    expected.refund_amount as expected_refund,
    actual.refund_amount as actual_refund
from expected
cross join actual
where coalesce(expected.collected_amount, 0) <> coalesce(actual.collected_amount, 0)
    or coalesce(expected.refund_amount, 0) <> coalesce(actual.refund_amount, 0)
