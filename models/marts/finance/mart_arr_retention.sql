-- Grain: one row per customer. Holds ARR, lifetime revenue and acquisition cost
-- so that CAC is never repeated across invoice rows.
with customers as (

    select
        customer_id,
        acquisition_channel,
        acquisition_cost,
        created_at
    from {{ ref('dim_customers', v=1) }}

),

subscription_totals as (

    select
        customer_id,
        count(*) as subscription_count,
        sum(case when is_active_subscription then 1 else 0 end) as active_subscription_count,
        sum(case when is_active_subscription then arr_amount else 0 end) as active_arr,
        sum(case when is_active_subscription then mrr_amount else 0 end) as active_mrr
    from {{ ref('fct_subscriptions', v=1) }}
    group by customer_id

),

latest_subscription as (

    select
        customer_id,
        plan_tier
    from {{ ref('fct_subscriptions', v=1) }}
    qualify row_number() over (
        partition by customer_id
        order by started_at desc, subscription_id desc
    ) = 1

),

revenue_totals as (

    select
        customer_id,
        sum(recognized_revenue - refund_amount) as lifetime_net_revenue
    from {{ ref('mart_finance_revenue') }}
    group by customer_id

)

select
    customers.customer_id::varchar as customer_id,
    customers.acquisition_channel::varchar as acquisition_channel,
    coalesce(latest_subscription.plan_tier, 'none')::varchar as plan_tier,
    customers.created_at::date as signup_date,
    customers.acquisition_cost::number(18,2) as acquisition_cost,
    coalesce(subscription_totals.active_subscription_count, 0)::number(38,0) as active_subscription_count,
    coalesce(subscription_totals.active_mrr, 0)::number(18,2) as active_mrr,
    coalesce(subscription_totals.active_arr, 0)::number(18,2) as active_arr,
    coalesce(revenue_totals.lifetime_net_revenue, 0)::number(18,2) as lifetime_net_revenue,
    (case
        when coalesce(subscription_totals.subscription_count, 0) = 0 then 'never_subscribed'
        when coalesce(subscription_totals.active_subscription_count, 0) > 0 then 'retained'
        else 'churned'
    end)::varchar as retention_status
from customers
left join subscription_totals
    on customers.customer_id = subscription_totals.customer_id
left join latest_subscription
    on customers.customer_id = latest_subscription.customer_id
left join revenue_totals
    on customers.customer_id = revenue_totals.customer_id
