-- Fails if the incremental subscriptions fact differs from staging
-- (missing rows, extra rows, or stale status and MRR).
select
    coalesce(fct.subscription_id, staged.subscription_id) as subscription_id
from {{ ref('fct_subscriptions', v=1) }} as fct
full outer join {{ ref('stg_neon__subscriptions') }} as staged
    on fct.subscription_id = staged.subscription_id
where fct.subscription_id is null
    or staged.subscription_id is null
    or fct.subscription_status <> staged.subscription_status
    or fct.plan_tier <> staged.plan_tier
    or fct.mrr_amount <> staged.mrr_amount
