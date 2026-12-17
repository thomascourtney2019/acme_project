-- Every customer in staging should show up exactly once in dim_customers.
-- Any row this query returns is a customer that was lost or duplicated.
select
    staged.customer_id
from {{ ref('stg_neon__customers') }} as staged
left join {{ ref('dim_customers') }} as dim
    on staged.customer_id = dim.customer_id
group by staged.customer_id
having count(dim.customer_id) <> 1
