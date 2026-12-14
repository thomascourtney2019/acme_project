with source as (

    select
        campaign_id,
        campaign_name,
        acquisition_channel,
        campaign_spend,
        start_date,
        end_date
    from {{ source('neon', 'campaigns') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    campaign_id::varchar as campaign_id,
    trim(campaign_name)::varchar as campaign_name,
    lower(trim(acquisition_channel))::varchar as acquisition_channel,
    coalesce(campaign_spend, 0)::number(18,2) as campaign_spend,
    start_date::date as start_date,
    end_date::date as end_date
from source
