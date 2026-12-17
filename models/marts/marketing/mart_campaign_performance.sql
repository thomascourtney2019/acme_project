-- Marketing mart: one row per campaign.
-- It is built on Core Data's dim_customers and fct_invoices, so Marketing
-- uses the same customer and invoice definitions Finance does.

-- Step 1: customers that came in through a campaign
with customers as (

    select
        customer_id,
        campaign_id
    from {{ ref('dim_customers') }}
    where campaign_id is not null

),

-- Step 2: customers who have paid at least one invoice
paying_customers as (

    select distinct customer_id
    from {{ ref('fct_invoices') }}
    where invoice_status = 'paid'

),

-- Step 3: count acquired and paying customers for each campaign.
-- count(column) skips nulls, so it only counts customers that matched in the join.
by_campaign as (

    select
        customers.campaign_id,
        count(*) as acquired_customers,
        count(paying_customers.customer_id) as paying_customers
    from customers
    left join paying_customers
        on customers.customer_id = paying_customers.customer_id
    group by customers.campaign_id

)

-- Step 4: put the counts next to each campaign's spend and work out the ratios.
-- nullif(..., 0) turns a zero into a null so we never divide by zero.
select
    campaigns.campaign_id::varchar as campaign_id,
    campaigns.campaign_name::varchar as campaign_name,
    campaigns.acquisition_channel::varchar as acquisition_channel,
    campaigns.campaign_spend::number(18,2) as campaign_spend,
    coalesce(by_campaign.acquired_customers, 0)::number(38,0) as acquired_customers,
    coalesce(by_campaign.paying_customers, 0)::number(38,0) as paying_customers,
    (coalesce(by_campaign.paying_customers, 0) / nullif(by_campaign.acquired_customers, 0))::number(18,4) as conversion_rate,
    (campaigns.campaign_spend / nullif(by_campaign.acquired_customers, 0))::number(18,2) as cost_per_acquired_customer,
    (campaigns.campaign_spend / nullif(by_campaign.paying_customers, 0))::number(18,2) as cost_per_paying_customer
from {{ ref('stg_neon__campaigns') }} as campaigns
left join by_campaign
    on campaigns.campaign_id = by_campaign.campaign_id
