with source as (

    select
        payment_id,
        invoice_id,
        payment_amount,
        payment_status,
        paid_at,
        _fivetran_synced
    from {{ source('neon', 'payments') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    payment_id::varchar as payment_id,
    invoice_id::varchar as invoice_id,
    coalesce(payment_amount, 0)::number(18,2) as payment_amount,
    lower(payment_status)::varchar as payment_status,
    paid_at::timestamp_ntz as paid_at,
    _fivetran_synced::timestamp_ntz as source_synced_at
from source
