-- Run in the Neon SQL editor. All data is synthetic.
-- All five tables live in ONE Neon schema called staging. This script only touches
-- that schema. With the existing Fivetran connector (prefix 'postgres') they land in
-- FIVETRAN.POSTGRES_STAGING, which is the raw_schema in dbt_project.yml.
-- Fivetran adds _fivetran_deleted and _fivetran_synced; do NOT create them here.
-- Every table has a primary key so updates and deletes replicate correctly.
drop schema if exists staging cascade;
create schema staging;

create table staging.campaigns (
    campaign_id integer primary key,
    campaign_name varchar(200) not null,
    acquisition_channel varchar(50) not null,
    campaign_spend numeric(18,2) not null,
    start_date date not null,
    end_date date,
    updated_at timestamp not null default current_timestamp
);

create table staging.customers (
    customer_id integer primary key,
    customer_name varchar(200) not null,
    email varchar(320) not null,
    company_name varchar(200) not null,
    country_code varchar(2) not null,
    campaign_id integer references staging.campaigns (campaign_id),
    signed_up_at timestamp not null,
    is_active boolean not null,
    updated_at timestamp not null default current_timestamp
);

create table staging.subscriptions (
    subscription_id integer primary key,
    customer_id integer not null,
    plan_tier varchar(30) not null,
    subscription_status varchar(30) not null,
    mrr_amount numeric(18,2) not null,
    started_at timestamp not null,
    canceled_at timestamp,
    updated_at timestamp not null default current_timestamp
);

create table staging.invoices (
    invoice_id integer primary key,
    customer_id integer not null,
    subscription_id integer not null,
    invoice_date date not null,
    invoice_amount numeric(18,2) not null,
    invoice_status varchar(30) not null,
    updated_at timestamp not null default current_timestamp
);

create table staging.payments (
    payment_id integer primary key,
    invoice_id integer not null,
    payment_amount numeric(18,2) not null,
    payment_status varchar(30) not null,
    paid_at timestamp not null,
    updated_at timestamp not null default current_timestamp
);

insert into staging.campaigns
    (campaign_id, campaign_name, acquisition_channel, campaign_spend, start_date, end_date)
values
    (1, 'Spring Search', 'paid_search', 36000.00, '2026-01-01', '2026-03-31'),
    (2, 'LinkedIn ABM', 'paid_social', 54000.00, '2026-01-15', '2026-04-30'),
    (3, 'Data Summit', 'events', 72000.00, '2026-02-01', '2026-02-28'),
    (4, 'Partner Referral', 'partner', 12000.00, '2026-01-01', null),
    (5, 'Webinar Series', 'content', 9000.00, '2026-03-01', '2026-06-30');

-- 60 customers. Every sixth one is organic (no campaign).
insert into staging.customers
    (customer_id, customer_name, email, company_name, country_code, campaign_id, signed_up_at, is_active)
select
    1000 + n,
    'Customer ' || n,
    'user' || n || '@example.com',
    'Company ' || n,
    case n % 3 when 0 then 'US' when 1 then 'GB' else 'DE' end,
    case when n % 6 = 0 then null else n % 6 end,
    timestamp '2026-01-05 09:00:00' + (n % 6) * interval '31 days' + (n % 20) * interval '1 day',
    n % 11 <> 0
from generate_series(1, 60) as g(n);

insert into staging.subscriptions
    (subscription_id, customer_id, plan_tier, subscription_status, mrr_amount, started_at, canceled_at)
select
    customer_id + 4000,
    customer_id,
    case customer_id % 5 when 0 then 'enterprise' when 1 then 'growth' when 2 then 'growth' else 'starter' end,
    case when is_active then 'active' else 'canceled' end,
    case customer_id % 5 when 0 then 2500.00 when 1 then 900.00 when 2 then 900.00 else 300.00 end,
    signed_up_at,
    case when is_active then null else timestamp '2026-10-01 00:00:00' end
from staging.customers;

-- One invoice per month from signup until December 2026 (or cancellation).
insert into staging.invoices
    (invoice_id, customer_id, subscription_id, invoice_date, invoice_amount, invoice_status)
select
    s.subscription_id * 100 + m.n,
    s.customer_id,
    s.subscription_id,
    cast(s.started_at + m.n * interval '1 month' as date),
    s.mrr_amount,
    case
        when (s.customer_id + m.n) % 29 = 0 then 'void'
        when cast(s.started_at + m.n * interval '1 month' as date) >= date '2026-12-01' then 'open'
        else 'paid'
    end
from staging.subscriptions as s
cross join generate_series(0, 11) as m(n)
where s.started_at + m.n * interval '1 month' < coalesce(s.canceled_at, timestamp '2026-12-15 00:00:00');

insert into staging.payments
    (payment_id, invoice_id, payment_amount, payment_status, paid_at)
select
    invoice_id * 10 + 1,
    invoice_id,
    invoice_amount,
    'succeeded',
    cast(invoice_date as timestamp) + interval '2 days'
from staging.invoices
where invoice_status = 'paid';

-- A few refunds.
insert into staging.payments
    (payment_id, invoice_id, payment_amount, payment_status, paid_at)
select
    invoice_id * 10 + 2,
    invoice_id,
    invoice_amount,
    'refunded',
    cast(invoice_date as timestamp) + interval '9 days'
from staging.invoices
where invoice_status = 'paid' and invoice_id % 37 = 0;
