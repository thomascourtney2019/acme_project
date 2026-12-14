-- Fails if the shared dimension drops or duplicates customers.
select
    staged.customer_id
from {{ ref('stg_neon__customers') }} as staged
left join {{ ref('dim_customers', v=1) }} as dim
    on staged.customer_id = dim.customer_id
group by staged.customer_id
having count(dim.customer_id) <> 1
