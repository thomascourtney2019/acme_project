-- Grain: one row per campaign. Built straight on the shared models, so Marketing
-- reuses Core Data's customer and subscription definitions with no copied logic.
with campaigns as (

    select
        campaign_id,
        campaign_name,
        acquisition_channel,
        campaign_spend
    from {{ ref('stg_neon__campaigns') }}

),

customers as (

    select
        customer_id,
        campaign_id
    from {{ ref('dim_customers', v=1) }}
    where campaign_id is not null

),

subscriptions as (

    select
        customer_id,
        count(*) as subscription_count,
        sum(case when is_active_subscription then mrr_amount else 0 end) as active_mrr
    from {{ ref('fct_subscriptions', v=1) }}
    group by customer_id

),

attribution as (

    select
        customers.campaign_id,
        count(*) as acquired_customers,
        sum(case when coalesce(subscriptions.subscription_count, 0) > 0 then 1 else 0 end) as converted_customers,
        sum(coalesce(subscriptions.active_mrr, 0)) as active_mrr
    from customers
    left join subscriptions
        on customers.customer_id = subscriptions.customer_id
    group by customers.campaign_id

)

select
    campaigns.campaign_id::varchar as campaign_id,
    campaigns.campaign_name::varchar as campaign_name,
    campaigns.acquisition_channel::varchar as acquisition_channel,
    campaigns.campaign_spend::number(18,2) as campaign_spend,
    coalesce(attribution.acquired_customers, 0)::number(38,0) as acquired_customers,
    coalesce(attribution.converted_customers, 0)::number(38,0) as converted_customers,
    (coalesce(attribution.converted_customers, 0) / nullif(attribution.acquired_customers, 0))::number(18,4) as conversion_rate,
    coalesce(attribution.active_mrr, 0)::number(18,2) as active_mrr,
    (campaigns.campaign_spend / nullif(attribution.acquired_customers, 0))::number(18,2) as cost_per_acquired_customer,
    -- Months of current MRR needed to earn back the campaign spend.
    (campaigns.campaign_spend / nullif(attribution.active_mrr, 0))::number(18,2) as simple_payback_months
from campaigns
left join attribution
    on campaigns.campaign_id = attribution.campaign_id
