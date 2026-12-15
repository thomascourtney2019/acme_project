with source as (

    select
        invoice_id,
        customer_id,
        subscription_id,
        invoice_date,
        invoice_amount,
        invoice_status,
        _fivetran_synced
    from {{ source('neon', 'invoices') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    invoice_id::varchar as invoice_id,
    customer_id::varchar as customer_id,
    subscription_id::varchar as subscription_id,
    invoice_date::date as invoice_date,
    coalesce(invoice_amount, 0)::number(18,2) as invoice_amount,
    lower(invoice_status)::varchar as invoice_status,
    _fivetran_synced::timestamp_ntz as source_synced_at
from source
