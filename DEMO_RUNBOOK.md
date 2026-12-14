# Acme Co. demo runbook (December 22)

One dbt project, `shared_architecture`, serves Marketing and Finance. Fivetran lands Neon Postgres into Snowflake (`FIVETRAN.FIVETRAN_RESELECT_THENCEFORTH_STAGING`).

```
Neon  --Fivetran-->  raw tables  -->  staging  -->  shared (core_data, public, contracts)
                                                      |-- marts/marketing  (group marketing)
                                                      |-- marts/finance    (group finance)
                                                      '-- marts/semantic_layer (MetricFlow)
```

## 0. Check these first (they can sink the demo)

| Risk | Why it matters | Action |
|---|---|---|
| dbt State | It is a billed feature with a 30-day trial. It needs a dbt account, and Snowflake is supported. `dbt state explain` needs dbt v2.0+ (Fusion); on dbt platform use the **Explain** tab on the job run instead. | Enable it on your account now and confirm it works on a rehearsal run. Section 2.4.3 has a fallback. |
| Semantic Layer spec | The YAML here uses the legacy spec, which every engine supports. The new embedded spec needs Fusion, dbt Core 1.12 or the platform Latest track. | Run `dbt sl validate`. If asked, say migration is one `dbt-autofix` command. |
| Semantic Layer plan | The Semantic Layer APIs need a Starter, Enterprise or Enterprise+ plan. | Confirm your account. `dbt sl query` from the Cloud CLI uses them. |
| Contract timing | A failed contract stops the model before it replaces the table, and skips everything downstream. It is not a compile-only check. | Say "stops before the table is replaced". |
| Versioned model names | `dim_customers` and `fct_subscriptions` are versioned (`v: 1`). Refs must be `ref('dim_customers', v=1)`. The tables keep the plain names through an alias. | Use the v=1 form in anything you type live. |
| `ACCOUNTADMIN` | It is in your profile. An engineering manager will likely object. | Create a least-privilege `TRANSFORMER` role, or call it a sandbox shortcut. |
| Freshness | `_fivetran_synced` only advances when a row changes. | Run part A of `seed/neon_demo_day.sql` and sync that morning. |

## 1. One-time setup

### 1.1 Neon
1. Logical replication must be on (Settings > Logical Replication > Enable). If your Fivetran connector already syncs from this Neon project, it is on already, and this step cannot be undone.
2. Run the seed below (same as `seed/neon_seed.sql`). It only drops and recreates a schema called `staging`. Every table has a primary key, and all five live in that schema.
3. Add the new tables to the publication your connector already uses. Find its name, then add the tables:
```sql
SELECT pubname, puballtables FROM pg_publication;
-- If puballtables is true, skip the next statement.
ALTER PUBLICATION <your_publication_name> ADD TABLE
  staging.customers, staging.campaigns,
  staging.subscriptions, staging.invoices, staging.payments;
```
Only for a brand-new setup with no existing connector, create a publication and slot instead:
```sql
CREATE PUBLICATION fivetran_pub FOR TABLE
  staging.customers, staging.campaigns,
  staging.subscriptions, staging.invoices, staging.payments;
SELECT pg_create_logical_replication_slot('fivetran_slot', 'pgoutput');
```
Re-running the seed drops the tables, which removes them from the publication, so add them back afterwards.

```sql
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
```

### 1.2 Fivetran
Use your existing PostgreSQL connector (prefix `postgres`). It already points at Neon's direct host.
1. Open the connector > **Schema** tab. Find the `staging` schema, select it and its five tables (`customers`, `campaigns`, `subscriptions`, `invoices`, `payments`). If it is missing, use **Reload schema** first.
2. On `staging.customers`, **hash the `email` column** before the first sync.
3. Confirm the sync mode is soft delete, then run a sync.
4. In Snowflake, confirm the landing schema and tables:
```sql
SELECT table_schema, table_name
FROM FIVETRAN.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'POSTGRES_STAGING' ORDER BY 2;
```
You should see five tables. If the schema has a different name, change `raw_schema` in `dbt_project.yml`.
5. Add Fivetran's IPs to Neon's IP Allow list if you use one.

### 1.3 Snowflake and dbt
- Your `dbt_projects_profiles.yml` is in the repo root. For local dbt Core, copy `profiles.yml.example` to `~/.dbt/profiles.yml` and add key-pair credentials. Never commit a `.p8` key.
- In dbt platform: connect the repo, set the project to this repo's root, and add the same connection values.
- Create a **Production** environment and a job: `dbt source freshness` then `dbt build`. Run it once successfully.
- Create a CI job (compare to Production, defer on): `dbt build --select state:modified+`.
- Enable dbt State on the environment (Enable dbt State > By environment).

### 1.4 No Fivetran yet, or a backup for demo day
Run `seed/snowflake_rehearsal_seed.sql`. It creates a separate schema, `FIVETRAN_REHEARSAL_RAW`, so it cannot overwrite Fivetran's tables. Then:
```bash
dbt build --vars '{raw_schema: FIVETRAN_REHEARSAL_RAW}'
```

## 2. Demo script

### 2.1 Managed ingestion and governance (Fivetran)
Show the sync, the hashed email, and then run part B (delete) or C (new column) of `seed/neon_demo_day.sql` and sync again.
```sql
SELECT payment_id, _fivetran_deleted, _fivetran_synced
FROM FIVETRAN.FIVETRAN_RESELECT_THENCEFORTH_STAGING.PAYMENTS WHERE _fivetran_deleted;
SELECT customer_id, email FROM FIVETRAN.FIVETRAN_RESELECT_THENCEFORTH_STAGING.CUSTOMERS LIMIT 5;
```
A new column lands in raw automatically. It reaches the marts only when someone adds it on purpose.

### 2.2 One governed foundation
```bash
dbt deps
dbt source freshness
dbt build
dbt ls --select +mart_finance_revenue
```
In Explorer or the DAG, show `dim_customers` and `fct_subscriptions` (group `core_data`, public) feeding both `marts/marketing` and `marts/finance`. Point out that neither team rebuilt customer or subscription logic.

### 2.3 Schema drift stopped by the contract
In `models/shared/dim_customers.sql`, change:
```sql
customers.customer_id::varchar as customer_id,
-- to
customers.customer_id::number(38,0) as customer_id,
```
```bash
dbt build --select dim_customers+
```
Expected: `This model has an enforced contract that failed`, with `customer_id` shown as a data type mismatch. `dim_customers` is not replaced, and the Marketing and Finance marts that depend on it are skipped, so nobody downstream sees a changed column. Revert:
```bash
git checkout -- models/shared/dim_customers.sql
```
If asked how to ship it for real: add `v: 2` next to `v: 1`, set a `deprecation_date` on v1, and let each team migrate.

### 2.3.1 A safe change
Add to the final select of `dim_customers.sql` (add a comma after `is_active`):
```sql
date_trunc('month', customers.created_at)::date as signup_month
```
Add under `columns:` for `dim_customers` in `shared_schema.yml`:
```yaml
      - name: signup_month
        data_type: date
```
The contract passes and the build succeeds.

### 2.4 Compute efficiency
#### 2.4.1 dbt State on dbt platform (primary)
Run the Production job twice with nothing changed. Open the run, then the **Explain** tab: unchanged models show as skipped because their query is up to date and their upstream data is within freshness tolerance. Now change a row in Neon, sync in Fivetran, and run again: only the affected models rebuild. On dbt v2.0+, `dbt state explain` prints the same decisions.

The default `lag_tolerance` is 45 minutes. Tell the panel so they understand why a rebuild may not happen instantly.

#### 2.4.2 Slim CI with artifacts
Get the production artifacts **before** making the edit in 2.3.1.
```bash
# on main
dbt compile --target-path prod_artifacts
# on the branch, after editing
dbt ls    --select state:modified+ --state ./prod_artifacts
dbt build --select state:modified+ --defer --state ./prod_artifacts
```
Expected: `dim_customers` and everything that depends on it build, and nothing else. In dbt platform, deferral is set on the CI job, so open a pull request and show the CI run.

Note: a modified incremental model builds in full in an empty CI schema. `dbt clone` first avoids that.

#### 2.4.3 Only rebuild what has new data
```bash
dbt source freshness
cp target/sources.json prod_artifacts/
# change a row in Neon, sync in Fivetran, then
dbt source freshness
dbt build --select source_status:fresher+ --state ./prod_artifacts
```
`prod_artifacts/` also needs a `manifest.json` from 2.4.2. Use this if dbt State is not available on your account.

### 2.5 One metric definition
Run these in dbt platform Studio or the Cloud CLI. dbt Core users: replace `dbt sl` with `mf`, and `--order-by` with `--order`.
```bash
dbt sl validate
dbt sl query --metrics total_recognized_revenue,net_revenue,active_arr,customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio
dbt sl query --metrics customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio --group-by customer__acquisition_channel
dbt sl query --metrics net_revenue --group-by metric_time__month --order-by metric_time__month
dbt sl query --metrics net_revenue,active_subscription_count --group-by customer__plan_tier
```
Baseline from the seed data (before any live deletes):

| Recognized revenue | Net revenue | Active ARR | CAC | CAC payback | Realized LTV:CAC |
|---|---|---|---|---|---|
| 498,100 | 488,500 | 646,800 | 3,660 | 5.2 months | 1.67 |

| Channel | CAC | Payback (months) | LTV:CAC |
|---|---|---|---|
| content | 900 | 1.3 | 5.26 |
| partner | 1,200 | 1.7 | 4.19 |
| paid_search | 3,600 | 6.2 | 2.11 |
| paid_social | 5,400 | 7.1 | 1.29 |
| events | 7,200 | 9.5 | 0.87 |

**Line for the economic buyer:** "Events has not yet earned back its spend; content has, five times over. Finance and Marketing see the same number, and so does an AI agent that queries the Semantic Layer." These are synthetic figures, so present them as an illustration.

Definitions to state if asked: CAC is for paid-acquired customers only. LTV is realized to date at an assumed 80% gross margin, not a forecast. Plan tier is the current plan. Grouping by `metric_time` on CAC cohorts by signup date, while revenue uses invoice date.

## 3. Suggested 60 minutes
| Min | Segment |
|---|---|
| 0-5 | Intros, confirm each persona's concern |
| 5-10 | Problem: duplicate pipelines, silent drift, metric disagreement |
| 10-18 | Fivetran ingestion |
| 18-30 | Shared foundation and contract failure |
| 30-37 | Compute efficiency (dbt State, Slim CI) |
| 37-44 | Semantic Layer and the channel table |
| 44-48 | ROI, customer proof, next step (e.g. 2-week pilot on one Finance report) |
| 48-52 | Your three asks of the company (out of role) |
| 52-60 | Buffer and feedback |

## 4. Likely objections
- **"Why one project and not one per team?"** One project is the fastest way to remove duplication. Groups and access modifiers keep ownership clear, and the project can be split into a multi-project Mesh later without changing the contracts.
- **"Does this stop full rebuilds?"** It reduces them. The revenue mart writes only changed invoices, and dbt State or Slim CI skip unchanged models. Views are cheap, and the customer-grain marts still rebuild in full when their inputs change.
- **"Why a row hash instead of a timestamp filter?"** Deleted payments and shared-model changes do not advance a finance timestamp. At larger volume, move to a watermark or microbatch with a periodic reconcile.
- **"Is hashed email anonymous?"** No. It is pseudonymous and can be matched against known addresses. Restrict raw access, and note that customer names are still exposed in the public shared model.
- **"Do AI agents get the same numbers?"** They do when they query through the Semantic Layer (APIs or the dbt MCP server). Raw SQL against tables bypasses it.

## 5. Fallback
Record a full run beforehand. Keep screenshots of the contract error, the Explain tab, and the metric output.
