-- Staging model for invoices: one row per invoice.
-- invoice_status is one of: paid, open, void.

select
    invoice_id::varchar as invoice_id,
    customer_id::varchar as customer_id,
    invoice_date::date as invoice_date,
    coalesce(invoice_amount, 0)::number(18,2) as invoice_amount,
    lower(invoice_status)::varchar as invoice_status
from {{ source('neon', 'invoices') }}

-- skip rows Fivetran has flagged as deleted
where coalesce(_fivetran_deleted, false) = false
