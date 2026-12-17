-- Staging model for payments: one row per payment.
-- A refund is just a payment whose status is 'refunded'.

select
    payment_id::varchar as payment_id,
    invoice_id::varchar as invoice_id,
    coalesce(payment_amount, 0)::number(18,2) as payment_amount,
    lower(payment_status)::varchar as payment_status
from {{ source('neon', 'payments') }}

-- skip rows Fivetran has flagged as deleted
where coalesce(_fivetran_deleted, false) = false
