-- Incremental data for the demo. Run in the Neon SQL editor, AFTER neon_seed.sql has been
-- loaded, synced by Fivetran and built once with dbt. All data is synthetic.
--
-- Run ONE part at a time. After each part: sync the Fivetran connection, then run
--   dbt build
-- and watch how few rows are rewritten (see the "Expect" line on each part).
-- Parts A to F add or change data. Part G deletes data (run its two statements separately).
-- Every change sets updated_at, but dbt keys off Fivetran's _fivetran_synced, not updated_at.

-- ---------------------------------------------------------------------------
-- A) New business: one campaign, six customers, six subscriptions, first invoices, payments.
--    Expect: dim_customers rebuilt (small table). fct_subscriptions: +6 rows.
--            mart_finance_revenue: +6 invoices, nothing else rewritten.
-- ---------------------------------------------------------------------------
insert into staging.campaigns
    (campaign_id, campaign_name, acquisition_channel, campaign_spend, start_date, end_date)
values (6, 'Year-End Webinar', 'content', 15000.00, '2026-11-01', null);

insert into staging.customers
    (customer_id, customer_name, email, company_name, country_code, campaign_id, signed_up_at, is_active)
select
    1060 + n,
    'Customer ' || (60 + n),
    'user' || (60 + n) || '@example.com',
    'Company ' || (60 + n),
    case n % 3 when 0 then 'US' when 1 then 'GB' else 'DE' end,
    case when n <= 4 then 6 else null end,
    timestamp '2026-11-18 09:00:00' + (n - 1) * interval '4 days',
    true
from generate_series(1, 6) as g(n);

insert into staging.subscriptions
    (subscription_id, customer_id, plan_tier, subscription_status, mrr_amount, started_at, canceled_at)
select
    customer_id + 4000,
    customer_id,
    case customer_id % 3 when 0 then 'enterprise' when 1 then 'growth' else 'starter' end,
    'active',
    case customer_id % 3 when 0 then 2500.00 when 1 then 900.00 else 300.00 end,
    signed_up_at,
    null
from staging.customers
where customer_id > 1060;

insert into staging.invoices
    (invoice_id, customer_id, subscription_id, invoice_date, invoice_amount, invoice_status)
select
    subscription_id * 100,
    customer_id,
    subscription_id,
    cast(started_at as date),
    mrr_amount,
    case when cast(started_at as date) >= date '2026-12-01' then 'open' else 'paid' end
from staging.subscriptions
where subscription_id > 5060;

insert into staging.payments
    (payment_id, invoice_id, payment_amount, payment_status, paid_at)
select
    invoice_id * 10 + 1, invoice_id, invoice_amount, 'succeeded',
    cast(invoice_date as timestamp) + interval '2 days'
from staging.invoices
where invoice_id >= 506100 and invoice_status = 'paid';

-- ---------------------------------------------------------------------------
-- B) A late payment: the oldest open invoice is paid.
--    Expect: exactly 1 invoice rewritten in mart_finance_revenue.
--            (An invoice-only watermark would still catch this one, because the invoice
--             row changes too. Part E is the case it would miss.)
-- ---------------------------------------------------------------------------
with target as (
    select min(invoice_id) as invoice_id
    from staging.invoices
    where invoice_status = 'open' and invoice_id < 506000
),
paid as (
    update staging.invoices
    set invoice_status = 'paid', updated_at = current_timestamp
    where invoice_id = (select invoice_id from target)
    returning invoice_id, invoice_amount, invoice_date
)
insert into staging.payments (payment_id, invoice_id, payment_amount, payment_status, paid_at)
select invoice_id * 10 + 1, invoice_id, invoice_amount, 'succeeded', current_timestamp
from paid;

-- ---------------------------------------------------------------------------
-- C) An upgrade: customer 1002 moves from growth to enterprise.
--    Expect: fct_subscriptions: 1 row merged.
--            mart_finance_revenue: that customer's invoices are rewritten with the new
--            plan_tier (about 10 rows, not all 526).
-- ---------------------------------------------------------------------------
update staging.subscriptions
set plan_tier = 'enterprise', mrr_amount = 2500.00, updated_at = current_timestamp
where subscription_id = 5002;

-- ---------------------------------------------------------------------------
-- D) A cancellation: customer 1003 churns.
--    Expect: fct_subscriptions: 1 row merged. mart_finance_revenue: that customer's invoices are
--            rewritten (about 9 rows), because the customer row they depend on was re-synced.
--            mart_arr_retention (rebuilt each run) shows the customer as churned.
-- ---------------------------------------------------------------------------
update staging.subscriptions
set subscription_status = 'canceled', canceled_at = current_timestamp, updated_at = current_timestamp
where subscription_id = 5003;

update staging.customers
set is_active = false, updated_at = current_timestamp
where customer_id = 1003;

-- ---------------------------------------------------------------------------
-- E) A refund arrives on an invoice whose own row does NOT change.
--    Expect: exactly 1 invoice rewritten. Only a watermark that also watches payments sees it.
-- ---------------------------------------------------------------------------
insert into staging.payments (payment_id, invoice_id, payment_amount, payment_status, paid_at)
select 5005012, invoice_id, invoice_amount, 'refunded', current_timestamp
from staging.invoices
where invoice_id = 500501;

-- ---------------------------------------------------------------------------
-- F) Re-attribution: customer 1007 moves from the Spring Search campaign to Partner Referral.
--    Expect: that customer's invoices (about 11 rows) are rewritten with the new campaign and channel.
--            No other customer's invoices change, and the invoice rows in Neon did not change.
--    (Channel totals and CAC by channel move too: see the metric query.)
-- ---------------------------------------------------------------------------
update staging.customers
set campaign_id = 4, updated_at = current_timestamp
where customer_id = 1007;

-- ---------------------------------------------------------------------------
-- G) Deletes. Run each statement on its own, then sync, then dbt build.
--    Fivetran keeps the row and sets _fivetran_deleted; dbt hides it and the mart removes it.
-- ---------------------------------------------------------------------------
-- G1) Delete one payment. Expect: that invoice's collected_amount drops, 1 invoice rewritten.
-- delete from staging.payments where payment_id = 5001011;

-- G2) Delete one invoice. Expect: 1 row removed from mart_finance_revenue.
-- delete from staging.invoices where invoice_id = 500103;
