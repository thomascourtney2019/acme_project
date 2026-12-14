with source as (

    select
        invoice_id,
        customer_id,
        subscription_id,
        invoice_date,
        invoice_amount,
        invoice_status
    from {{ source('neon_finance', 'invoices') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    invoice_id::number(38,0) as invoice_id,
    customer_id::number(38,0) as customer_id,
    subscription_id::number(38,0) as subscription_id,
    invoice_date::date as invoice_date,
    coalesce(invoice_amount, 0)::number(18,2) as invoice_amount,
    lower(invoice_status)::varchar as invoice_status
from source
