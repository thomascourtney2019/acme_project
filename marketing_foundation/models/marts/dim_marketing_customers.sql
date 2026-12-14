with customers as (

    select
        customer_id,
        customer_name,
        email_hash,
        company_name,
        country_code,
        campaign_id,
        signed_up_at,
        is_active
    from {{ ref('stg_neon__customers') }}

),

campaigns as (

    select
        campaign_id,
        campaign_name,
        acquisition_channel,
        campaign_spend
    from {{ ref('stg_neon__campaigns') }}

),

campaign_customer_counts as (

    select
        campaign_id,
        count(*) as acquired_customer_count
    from customers
    where campaign_id is not null
    group by campaign_id

)

select
    customers.customer_id::number(38,0) as customer_id,
    customers.customer_name::varchar as customer_name,
    customers.email_hash::varchar as email_hash,
    customers.company_name::varchar as company_name,
    customers.country_code::varchar as country_code,
    customers.campaign_id::number(38,0) as campaign_id,
    campaigns.campaign_name::varchar as campaign_name,
    coalesce(campaigns.acquisition_channel, 'organic')::varchar as acquisition_channel,
    -- Campaign spend split evenly across the customers it acquired.
    coalesce(
        campaigns.campaign_spend / nullif(campaign_customer_counts.acquired_customer_count, 0),
        0
    )::number(18,2) as acquisition_cost,
    customers.signed_up_at::timestamp_ntz as signed_up_at,
    customers.is_active::boolean as is_active
from customers
left join campaigns
    on customers.campaign_id = campaigns.campaign_id
left join campaign_customer_counts
    on customers.campaign_id = campaign_customer_counts.campaign_id
