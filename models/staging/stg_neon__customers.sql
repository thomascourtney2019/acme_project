with source as (

    select
        customer_id,
        customer_name,
        email,
        company_name,
        country_code,
        campaign_id,
        signed_up_at,
        is_active
    from {{ source('neon', 'customers') }}
    where coalesce(_fivetran_deleted, false) = false

)

select
    customer_id::varchar as customer_id,
    trim(customer_name)::varchar as customer_name,
    -- Defence in depth: if Fivetran column hashing is off, hash here so that
    -- clear-text email never reaches a downstream model.
    (case
        when email like '%@%' then sha2(lower(trim(email)), 256)
        else email
    end)::varchar as email_hash,
    trim(company_name)::varchar as company_name,
    upper(country_code)::varchar as country_code,
    campaign_id::varchar as campaign_id,
    signed_up_at::timestamp_ntz as created_at,
    coalesce(is_active, false)::boolean as is_active
from source
