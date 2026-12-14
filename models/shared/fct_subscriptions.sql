select
    subscription_id::varchar as subscription_id,
    customer_id::varchar as customer_id,
    plan_tier::varchar as plan_tier,
    subscription_status::varchar as subscription_status,
    (subscription_status = 'active')::boolean as is_active_subscription,
    mrr_amount::number(18,2) as mrr_amount,
    (mrr_amount * 12)::number(18,2) as arr_amount,
    started_at::timestamp_ntz as started_at,
    canceled_at::timestamp_ntz as canceled_at
from {{ ref('stg_neon__subscriptions') }}
