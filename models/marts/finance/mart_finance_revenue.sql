{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='invoice_id',
        on_schema_change='append_new_columns',
        post_hook="{% if is_incremental() %}delete from {{ this }} where invoice_id not in (select invoice_id from {{ ref('stg_neon__invoices') }}){% endif %}"
    )
}}

-- Grain: one row per invoice. Every join below is 1:1 on its right-hand side.
--
-- HOW IT LOADS
-- 1. change_signals collects, per invoice, the last time Fivetran re-synced ANY row the
--    invoice depends on: the invoice, its payments, its subscription, its customer and
--    that customer's campaign. It reads the raw tables, so soft-deleted rows count too.
-- 2. On an incremental run only invoices whose last change is newer than the watermark
--    (the largest last_source_synced_at already stored, minus a lookback window) are built.
-- 3. A built row is written only if its row_hash or last_source_synced_at differs from the
--    stored row. The row hash covers the business columns.
-- 4. The post_hook removes invoices that Fivetran has since soft-deleted.
-- on_schema_change is append_new_columns so that adding a column (as this change did) back-fills
-- itself on the next run. The contract in finance_schema.yml still pins the allowed columns.
-- A watermark on the invoices table alone would miss late payments, deleted payments and
-- customer or campaign changes, which re-attribute old invoices.
with change_signals as (

    select invoice_id::varchar as invoice_id, _fivetran_synced::timestamp_ntz as synced_at
    from {{ source('neon', 'invoices') }}

    union all

    select invoice_id::varchar, _fivetran_synced::timestamp_ntz
    from {{ source('neon', 'payments') }}

    union all

    select invoices.invoice_id::varchar, subscriptions._fivetran_synced::timestamp_ntz
    from {{ source('neon', 'invoices') }} as invoices
    inner join {{ source('neon', 'subscriptions') }} as subscriptions
        on invoices.subscription_id = subscriptions.subscription_id

    union all

    select invoices.invoice_id::varchar, customers._fivetran_synced::timestamp_ntz
    from {{ source('neon', 'invoices') }} as invoices
    inner join {{ source('neon', 'customers') }} as customers
        on invoices.customer_id = customers.customer_id

    union all

    select invoices.invoice_id::varchar, campaigns._fivetran_synced::timestamp_ntz
    from {{ source('neon', 'invoices') }} as invoices
    inner join {{ source('neon', 'customers') }} as customers
        on invoices.customer_id = customers.customer_id
    inner join {{ source('neon', 'campaigns') }} as campaigns
        on customers.campaign_id = campaigns.campaign_id

),

invoice_last_change as (

    select
        invoice_id,
        max(synced_at) as last_source_synced_at
    from change_signals
    group by invoice_id

),

invoices as (

    select
        staged_invoices.invoice_id,
        staged_invoices.customer_id,
        staged_invoices.subscription_id,
        staged_invoices.invoice_date,
        staged_invoices.invoice_amount,
        staged_invoices.invoice_status,
        invoice_last_change.last_source_synced_at
    from {{ ref('stg_neon__invoices') }} as staged_invoices
    inner join invoice_last_change
        on staged_invoices.invoice_id = invoice_last_change.invoice_id
    {% if is_incremental() %}
    where {{ watermark_predicate('invoice_last_change.last_source_synced_at', 'last_source_synced_at') }}
    {% endif %}

),

payments_by_invoice as (

    select
        invoice_id,
        sum(case when payment_status = 'succeeded' then payment_amount else 0 end) as collected_amount,
        sum(case when payment_status = 'refunded' then payment_amount else 0 end) as refund_amount
    from {{ ref('stg_neon__payments') }}
    where invoice_id in (select invoice_id from invoices)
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
        invoices.last_source_synced_at,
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
    hashed.row_hash::varchar as row_hash,
    hashed.last_source_synced_at::timestamp_ntz as last_source_synced_at
from hashed

{% if is_incremental() %}
left join {{ this }} as existing
    on hashed.invoice_id = existing.invoice_id
where existing.invoice_id is null
    or existing.row_hash <> hashed.row_hash
    {% if column_exists(this, 'last_source_synced_at') -%}
    or existing.last_source_synced_at is distinct from hashed.last_source_synced_at
    {%- else -%}
    or 1 = 1  {#- column not built yet: rewrite every row once to back-fill it -#}
    {%- endif %}
{% endif %}
