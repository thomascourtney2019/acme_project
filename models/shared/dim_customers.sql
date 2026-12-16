-- Core model: one row per customer, plus the campaign that brought them in.
-- Finance and Marketing both read from this, so the customer-to-campaign
-- logic only has to be written (and fixed) in one place.

select
    customers.customer_id::varchar as customer_id,
    customers.customer_name::varchar as customer_name,
    customers.company_name::varchar as company_name,
    customers.country_code::varchar as country_code,
    customers.campaign_id::varchar as campaign_id,
    campaigns.campaign_name::varchar as campaign_name,

    -- customers with no campaign still need a channel, so call them organic
    coalesce(campaigns.acquisition_channel, 'organic')::varchar as acquisition_channel,

    customers.created_at::timestamp_ntz as created_at
from {{ ref('stg_neon__customers') }} as customers

-- left join keeps customers that have no campaign
left join {{ ref('stg_neon__campaigns') }} as campaigns
    on customers.campaign_id = campaigns.campaign_id
