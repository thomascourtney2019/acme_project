-- Staging model for customers: one row per customer.
-- Staging is just a cleanup of the raw Fivetran table (rename, trim, cast).
-- No business rules live here.

select
    customer_id::varchar as customer_id,
    trim(customer_name)::varchar as customer_name,
    trim(company_name)::varchar as company_name,

    -- upper-case so 'us' and 'US' group together later
    upper(country_code)::varchar as country_code,

    -- the campaign that brought this customer in (empty means they came in organically)
    campaign_id::varchar as campaign_id,

    signed_up_at::timestamp_ntz as created_at

    -- email is left out on purpose, so personal data never reaches the models downstream
from {{ source('neon', 'customers') }}

-- Fivetran flags deleted rows instead of removing them, so filter those out here
where coalesce(_fivetran_deleted, false) = false
