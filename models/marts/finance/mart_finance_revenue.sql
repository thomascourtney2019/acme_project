-- Finance mart: one row per invoice, with the customer attributes Finance slices by.
-- It is built on Core Data's fct_invoices and dim_customers, so Finance and Marketing
-- share the same invoice and customer definitions.
--
-- This is where Finance's rule for recognized revenue lives. The sales metric adds up
-- the recognized_revenue column below, so the rule is written in exactly one place.

select
    invoices.invoice_id::varchar as invoice_id,
    invoices.customer_id::varchar as customer_id,
    invoices.invoice_date::date as invoice_date,
    invoices.invoice_status::varchar as invoice_status,

    -- customer attributes for slicing; the fallback labels keep reports readable
    -- if an invoice ever points at a customer we don't have
    coalesce(customers.country_code, 'unknown')::varchar as country_code,
    coalesce(customers.acquisition_channel, 'unattributed')::varchar as acquisition_channel,

    invoices.invoice_amount::number(18,2) as invoice_amount,

    -- the Finance rule: paid and open invoices count as revenue, void invoices count as zero
    (case
        when invoices.invoice_status in ('paid', 'open') then invoices.invoice_amount
        else 0
    end)::number(18,2) as recognized_revenue,

    invoices.collected_amount::number(18,2) as collected_amount,
    invoices.refund_amount::number(18,2) as refund_amount
from {{ ref('fct_invoices') }} as invoices

-- left join so an invoice is never dropped just because its customer record is missing
left join {{ ref('dim_customers') }} as customers
    on invoices.customer_id = customers.customer_id
