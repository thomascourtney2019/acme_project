-- Grain: one row per customer. Holds CAC, MRR and lifetime revenue so that
-- acquisition cost is never repeated across invoice rows.
with marketing as (

    select
        customer_id,
        acquisition_channel,
        acquisition_cost,
        signed_up_at
    from {{ ref('marketing_foundation', 'dim_marketing_customers', v=1) }}

),

subscriptions as (

    select
        customer_id,
        plan_tier,
        subscription_status,
        mrr_amount,
        started_at,
        subscription_id
    from {{ ref('stg_neon__subscriptions') }}

),

subscription_totals as (

    select
        customer_id,
        sum(case when subscription_status = 'active' then 1 else 0 end) as active_subscription_count,
        sum(case when subscription_status = 'active' then mrr_amount else 0 end) as active_mrr,
        min(started_at) as first_started_at
    from subscriptions
    group by customer_id

),

latest_subscription as (

    select
        customer_id,
        plan_tier
    from subscriptions
    qualify row_number() over (
        partition by customer_id
        order by started_at desc, subscription_id desc
    ) = 1

),

revenue_totals as (

    select
        customer_id,
        sum(recognized_revenue - refund_amount) as lifetime_net_revenue
    from {{ ref('fct_finance_revenue') }}
    group by customer_id

),

customer_spine as (

    select customer_id from marketing
    union
    select customer_id from subscription_totals
    union
    select customer_id from revenue_totals

)

select
    customer_spine.customer_id::number(38,0) as customer_id,
    coalesce(marketing.acquisition_channel, 'unattributed')::varchar as acquisition_channel,
    coalesce(latest_subscription.plan_tier, 'none')::varchar as plan_tier,
    coalesce(marketing.signed_up_at, subscription_totals.first_started_at)::date as signup_date,
    coalesce(marketing.acquisition_cost, 0)::number(18,2) as acquisition_cost,
    coalesce(subscription_totals.active_subscription_count, 0)::number(38,0) as active_subscription_count,
    coalesce(subscription_totals.active_mrr, 0)::number(18,2) as active_mrr,
    coalesce(revenue_totals.lifetime_net_revenue, 0)::number(18,2) as lifetime_net_revenue
from customer_spine
left join marketing
    on customer_spine.customer_id = marketing.customer_id
left join subscription_totals
    on customer_spine.customer_id = subscription_totals.customer_id
left join latest_subscription
    on customer_spine.customer_id = latest_subscription.customer_id
left join revenue_totals
    on customer_spine.customer_id = revenue_totals.customer_id
