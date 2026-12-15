-- Schema evolution for the demo. Run in the Neon SQL editor, one part at a time, then sync.
-- Fivetran adds the new columns and tables to Snowflake on its own. dbt keeps working
-- because every staging model selects explicit columns. Nothing reaches the marts until
-- someone opts in (see docs/schema_change_playbook.md).

-- A) A new column on an existing table, with a partial back-fill.
alter table staging.customers add column industry varchar(100);

update staging.customers
set industry = case customer_id % 4
        when 0 then 'software' when 1 then 'finance' when 2 then 'healthcare' else 'retail' end,
    updated_at = current_timestamp
where customer_id <= 1030;

-- B) A new column on a second table.
alter table staging.subscriptions add column contract_term_months integer;

update staging.subscriptions
set contract_term_months = case when plan_tier = 'enterprise' then 24 when plan_tier = 'growth' then 12 else 1 end,
    updated_at = current_timestamp
where subscription_id <= 5030;

-- C) A brand-new table (a new source). It lands in the raw schema once the connection
--    syncs it. dbt ignores it until you declare it in models/staging/sources.yml.
create table staging.support_tickets (
    ticket_id integer primary key,
    customer_id integer not null,
    severity varchar(20) not null,
    opened_at timestamp not null,
    resolved_at timestamp,
    updated_at timestamp not null default current_timestamp
);

insert into staging.support_tickets (ticket_id, customer_id, severity, opened_at, resolved_at)
select
    9000 + n,
    1000 + n,
    case n % 3 when 0 then 'high' when 1 then 'medium' else 'low' end,
    timestamp '2026-12-01 09:00:00' + n * interval '6 hours',
    case when n % 2 = 0 then timestamp '2026-12-10 12:00:00' else null end
from generate_series(1, 12) as g(n);

-- To undo parts A and B (the table in C can be dropped with: drop table staging.support_tickets):
-- alter table staging.customers drop column industry;
-- alter table staging.subscriptions drop column contract_term_months;
