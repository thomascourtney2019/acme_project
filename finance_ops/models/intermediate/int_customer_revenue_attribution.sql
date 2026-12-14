-- Grain: one row per invoice. Every join is 1:1 on the right-hand side.
with invoices as (

    select
        invoice_id,
        customer_id,
        subscription_id,
        invoice_date,
        invoice_amount,
        invoice_status
    from {{ ref('stg_neon__invoices') }}

),

subscriptions as (

    select
        subscription_id,
        plan_tier
    from {{ ref('stg_neon__subscriptions') }}

),

payments_by_invoice as (

    select
        invoice_id,
        sum(case when payment_status = 'succeeded' then payment_amount else 0 end) as collected_amount,
        sum(case when payment_status = 'refunded' then payment_amount else 0 end) as refund_amount
    from {{ ref('stg_neon__payments') }}
    group by invoice_id

),

customers as (

    select
        customer_id,
        campaign_id,
        campaign_name,
        acquisition_channel
    from {{ ref('marketing_foundation', 'dim_marketing_customers', v=1) }}

)

select
    invoices.invoice_id,
    invoices.customer_id,
    invoices.subscription_id,
    invoices.invoice_date,
    invoices.invoice_status,
    coalesce(subscriptions.plan_tier, 'unknown')::varchar as plan_tier,
    customers.campaign_id,
    customers.campaign_name,
    -- Left join: finance totals must reconcile even if marketing has no record.
    coalesce(customers.acquisition_channel, 'unattributed')::varchar as acquisition_channel,
    invoices.invoice_amount,
    (case
        when invoices.invoice_status in ('paid', 'open') then invoices.invoice_amount
        else 0
    end)::number(18,2) as recognized_revenue,
    coalesce(payments_by_invoice.collected_amount, 0)::number(18,2) as collected_amount,
    coalesce(payments_by_invoice.refund_amount, 0)::number(18,2) as refund_amount
from invoices
left join subscriptions
    on invoices.subscription_id = subscriptions.subscription_id
left join payments_by_invoice
    on invoices.invoice_id = payments_by_invoice.invoice_id
left join customers
    on invoices.customer_id = customers.customer_id
