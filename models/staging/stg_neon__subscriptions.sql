with source as (

    select
        subscription_id,
        customer_id,
        plan_tier,
        subscription_status,
        mrr_amount,
        started_at,
        canceled_at,
        _fivetran_synced
    from {{ source('neon', 'subscriptions') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    subscription_id::varchar as subscription_id,
    customer_id::varchar as customer_id,
    lower(plan_tier)::varchar as plan_tier,
    lower(subscription_status)::varchar as subscription_status,
    coalesce(mrr_amount, 0)::number(18,2) as mrr_amount,
    started_at::timestamp_ntz as started_at,
    canceled_at::timestamp_ntz as canceled_at,
    _fivetran_synced::timestamp_ntz as source_synced_at
from source
