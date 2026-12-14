-- Grain: one row per customer. Built on the shared models, no duplicated logic.
with customers as (

    select
        customer_id,
        campaign_id,
        campaign_name,
        acquisition_channel,
        acquisition_cost,
        created_at
    from {{ ref('dim_customers', v=1) }}

),

subscriptions as (

    select
        customer_id,
        count(*) as subscription_count,
        sum(case when is_active_subscription then mrr_amount else 0 end) as active_mrr
    from {{ ref('fct_subscriptions', v=1) }}
    group by customer_id

)

select
    customers.customer_id::varchar as customer_id,
    customers.campaign_id::varchar as campaign_id,
    customers.campaign_name::varchar as campaign_name,
    customers.acquisition_channel::varchar as acquisition_channel,
    customers.acquisition_cost::number(18,2) as acquisition_cost,
    customers.created_at::timestamp_ntz as created_at,
    (coalesce(subscriptions.subscription_count, 0) > 0)::boolean as is_converted_to_paid,
    coalesce(subscriptions.active_mrr, 0)::number(18,2) as active_mrr
from customers
left join subscriptions
    on customers.customer_id = subscriptions.customer_id
