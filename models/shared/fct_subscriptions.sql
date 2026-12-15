{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='subscription_id',
        on_schema_change='append_new_columns',
        post_hook="{% if is_incremental() %}delete from {{ this }} where subscription_id not in (select subscription_id from {{ ref('stg_neon__subscriptions') }}){% endif %}"
    )
}}

-- Grain: one row per subscription. Subscriptions change in place (status, plan, MRR),
-- so rows are merged on subscription_id.
-- Only rows Fivetran has re-synced since the last run are read. The lookback window
-- (var incremental_lookback_hours) is a safety margin for late-committed rows.
-- Rows soft-deleted by Fivetran are removed by the post_hook, because staging hides them.
select
    subscription_id::varchar as subscription_id,
    customer_id::varchar as customer_id,
    plan_tier::varchar as plan_tier,
    subscription_status::varchar as subscription_status,
    (subscription_status = 'active')::boolean as is_active_subscription,
    mrr_amount::number(18,2) as mrr_amount,
    (mrr_amount * 12)::number(18,2) as arr_amount,
    started_at::timestamp_ntz as started_at,
    canceled_at::timestamp_ntz as canceled_at,
    source_synced_at::timestamp_ntz as source_synced_at
from {{ ref('stg_neon__subscriptions') }}

{% if is_incremental() %}
where {{ watermark_predicate('source_synced_at', 'source_synced_at') }}
{% endif %}
