-- Staging model for marketing campaigns: one row per campaign.

select
    campaign_id::varchar as campaign_id,
    trim(campaign_name)::varchar as campaign_name,

    -- lower-case so 'Paid_Search' and 'paid_search' are the same channel
    lower(trim(acquisition_channel))::varchar as acquisition_channel,

    -- treat missing spend as zero so the cost math later on never hits a null
    coalesce(campaign_spend, 0)::number(18,2) as campaign_spend
from {{ source('neon', 'campaigns') }}

-- skip rows Fivetran has flagged as deleted
where coalesce(_fivetran_deleted, false) = false
