-- Grain: one row per campaign.
with campaigns as (

    select
        campaign_id,
        campaign_name,
        acquisition_channel,
        campaign_spend
    from {{ ref('stg_neon__campaigns') }}

),

attribution as (

    select
        campaign_id,
        count(*) as acquired_customers,
        sum(case when is_converted_to_paid then 1 else 0 end) as converted_customers,
        sum(active_mrr) as active_mrr
    from {{ ref('mart_marketing_attribution') }}
    where campaign_id is not null
    group by campaign_id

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
