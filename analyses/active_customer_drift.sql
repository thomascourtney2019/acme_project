-- Five reasonable ways to answer "how many active customers did we have in Q1?" and
-- "what was revenue per active customer?". Same data, same quarter, different numbers.
-- The governed definition is variant 1 (the active_customers metric, owned by Finance).
--
-- To run it:  dbt show --select active_customer_drift
-- It is an analysis, so nothing gets built in the warehouse.
-- The numbers in the comments are the results on the demo data.

with q1_invoices as (

    select customer_id, invoice_status, invoice_amount
    from {{ ref('fct_invoices') }}
    where invoice_date >= '2026-01-01' and invoice_date < '2026-04-01'

),

customers as (

    select
        customer_id::varchar as customer_id,
        is_active,
        signed_up_at
    from {{ source('neon', 'customers') }}
    where coalesce(_fivetran_deleted, false) = false

),

sales as (

    select sum(invoice_amount) as q1_sales
    from q1_invoices
    where invoice_status in ('paid', 'open')

)

-- 1. Customers with a paid or open invoice in the quarter (governed)
select '1. recognized invoice in Q1 (governed)' as variant,
       count(distinct customer_id) as active_customers,                 -- 29
       (select q1_sales from sales) / count(distinct customer_id) as revenue_per_customer   -- 1,975.86
from q1_invoices
where invoice_status in ('paid', 'open')

union all

-- 2. Customers with any invoice in the quarter, voids included
select '2. any invoice in Q1, voids included', count(distinct customer_id),   -- 30
       (select q1_sales from sales) / count(distinct customer_id)             -- 1,910.00
from q1_invoices

union all

-- 3. The is_active flag on the customer record
select '3. is_active flag', count(*),                                        -- 55
       (select q1_sales from sales) / count(*)                               -- 1,041.82
from customers
where is_active

union all

-- 4. Every customer we have
select '4. all customers', count(*),                                         -- 60
       (select q1_sales from sales) / count(*)                               -- 955.00
from customers

union all

-- 5. Signed up by the end of Q1 and still flagged active
select '5. signed up by Mar 31 and flagged active', count(*),                -- 28
       (select q1_sales from sales) / count(*)                               -- 2,046.43
from customers
where is_active and signed_up_at < '2026-04-01'

order by 1
