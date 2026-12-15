-- Finance data product: active ARR by acquisition channel.
-- Only PUBLIC models of the producer project are referenced, always by project name and version.
with customers as (

    select customer_id, acquisition_channel, acquisition_cost
    from {{ ref('shared_architecture', 'dim_customers', v=1) }}

),

subscriptions as (

    select customer_id, arr_amount, is_active_subscription
    from {{ ref('shared_architecture', 'fct_subscriptions', v=1) }}

)

select
    customers.acquisition_channel::varchar as acquisition_channel,
    count(distinct customers.customer_id)::number(38,0) as customers,
    sum(case when subscriptions.is_active_subscription then subscriptions.arr_amount else 0 end)::number(18,2) as active_arr
from customers
left join subscriptions
    on customers.customer_id = subscriptions.customer_id
group by 1
