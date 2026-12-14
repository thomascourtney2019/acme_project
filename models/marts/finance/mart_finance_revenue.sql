{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='invoice_id',
        on_schema_change='fail',
        post_hook="{% if is_incremental() %}delete from {{ this }} where invoice_id not in (select invoice_id from {{ ref('stg_neon__invoices') }}){% endif %}"
    )
}}

-- Grain: one row per invoice. Every join below is 1:1 on its right-hand side.
-- The post_hook removes invoices that Fivetran has since soft-deleted.
-- Changes are found with a row hash, so late payments, deleted payments and
-- shared-model changes are all picked up without a time watermark.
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

payments_by_invoice as (

    select
        invoice_id,
        sum(case when payment_status = 'succeeded' then payment_amount else 0 end) as collected_amount,
        sum(case when payment_status = 'refunded' then payment_amount else 0 end) as refund_amount
    from {{ ref('stg_neon__payments') }}
    group by invoice_id

),

subscriptions as (

    select
        subscription_id,
        plan_tier
    from {{ ref('fct_subscriptions', v=1) }}

),

customers as (

    select
        customer_id,
        campaign_id,
        campaign_name,
        acquisition_channel
    from {{ ref('dim_customers', v=1) }}

),

attributed as (

    select
        invoices.invoice_id,
        invoices.customer_id,
        invoices.subscription_id,
        invoices.invoice_date,
        invoices.invoice_status,
        coalesce(subscriptions.plan_tier, 'unknown') as plan_tier,
        customers.campaign_id,
        customers.campaign_name,
        -- Left join: finance totals must reconcile even if marketing has no record.
        coalesce(customers.acquisition_channel, 'unattributed') as acquisition_channel,
        invoices.invoice_amount,
        case
            when invoices.invoice_status in ('paid', 'open') then invoices.invoice_amount
            else 0
        end as recognized_revenue,
        coalesce(payments_by_invoice.collected_amount, 0) as collected_amount,
        coalesce(payments_by_invoice.refund_amount, 0) as refund_amount
    from invoices
    left join subscriptions
        on invoices.subscription_id = subscriptions.subscription_id
    left join payments_by_invoice
        on invoices.invoice_id = payments_by_invoice.invoice_id
    left join customers
        on invoices.customer_id = customers.customer_id

),

hashed as (

    select
        attributed.*,
        {{ dbt_utils.generate_surrogate_key([
            'customer_id', 'subscription_id', 'invoice_date', 'invoice_status',
            'plan_tier', 'campaign_id', 'campaign_name', 'acquisition_channel',
            'invoice_amount', 'recognized_revenue', 'collected_amount', 'refund_amount'
        ]) }} as row_hash
    from attributed

)

select
    hashed.invoice_id::varchar as invoice_id,
    hashed.customer_id::varchar as customer_id,
    hashed.subscription_id::varchar as subscription_id,
    hashed.invoice_date::date as invoice_date,
    hashed.invoice_status::varchar as invoice_status,
    hashed.plan_tier::varchar as plan_tier,
    hashed.campaign_id::varchar as campaign_id,
    hashed.campaign_name::varchar as campaign_name,
    hashed.acquisition_channel::varchar as acquisition_channel,
    hashed.invoice_amount::number(18,2) as invoice_amount,
    hashed.recognized_revenue::number(18,2) as recognized_revenue,
    hashed.collected_amount::number(18,2) as collected_amount,
    hashed.refund_amount::number(18,2) as refund_amount,
    hashed.row_hash::varchar as row_hash
from hashed

{% if is_incremental() %}
left join {{ this }} as existing
    on hashed.invoice_id = existing.invoice_id
where existing.invoice_id is null
    or existing.row_hash <> hashed.row_hash
{% endif %}
