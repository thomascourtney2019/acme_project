{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='invoice_id',
        on_schema_change='fail',
        post_hook="{% if is_incremental() %}delete from {{ this }} where invoice_id not in (select invoice_id from {{ ref('int_customer_revenue_attribution') }}){% endif %}"
    )
}}

-- The post_hook removes invoices that Fivetran has since soft-deleted.
-- Changes are detected with a row hash, so late payments, deleted payments and
-- upstream attribution changes are all picked up without a time watermark.
with attributed as (

    select
        invoice_id,
        customer_id,
        subscription_id,
        invoice_date,
        invoice_status,
        plan_tier,
        campaign_id,
        campaign_name,
        acquisition_channel,
        invoice_amount,
        recognized_revenue,
        collected_amount,
        refund_amount
    from {{ ref('int_customer_revenue_attribution') }}

),

hashed as (

    select
        invoice_id,
        customer_id,
        subscription_id,
        invoice_date,
        invoice_status,
        plan_tier,
        campaign_id,
        campaign_name,
        acquisition_channel,
        invoice_amount,
        recognized_revenue,
        collected_amount,
        refund_amount,
        {{ dbt_utils.generate_surrogate_key([
            'customer_id', 'subscription_id', 'invoice_date', 'invoice_status',
            'plan_tier', 'campaign_id', 'campaign_name', 'acquisition_channel',
            'invoice_amount', 'recognized_revenue', 'collected_amount', 'refund_amount'
        ]) }} as row_hash
    from attributed

)

select
    hashed.invoice_id::number(38,0) as invoice_id,
    hashed.customer_id::number(38,0) as customer_id,
    hashed.subscription_id::number(38,0) as subscription_id,
    hashed.invoice_date::date as invoice_date,
    hashed.invoice_status::varchar as invoice_status,
    hashed.plan_tier::varchar as plan_tier,
    hashed.campaign_id::number(38,0) as campaign_id,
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
