-- Fails if an invoice in the incremental revenue mart carries a different channel or campaign
-- from the customer's current record (catches customer or campaign changes that did not
-- re-attribute old invoices).
select
    revenue.invoice_id,
    revenue.acquisition_channel as mart_channel,
    customers.acquisition_channel as customer_channel
from {{ ref('mart_finance_revenue') }} as revenue
inner join {{ ref('dim_customers', v=1) }} as customers
    on revenue.customer_id = customers.customer_id
where revenue.acquisition_channel <> customers.acquisition_channel
    or coalesce(revenue.campaign_id, '') <> coalesce(customers.campaign_id, '')
