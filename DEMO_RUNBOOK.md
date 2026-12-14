# Acme Co. demo runbook (December 22)

One dbt project, `shared_architecture`, serves Marketing and Finance. Fivetran lands Neon Postgres into Snowflake (`FIVETRAN.POSTGRES_STAGING`).

```
Neon  --Fivetran-->  raw tables  -->  staging  -->  shared (core_data, public, contracts)
                                                      |-- marts/marketing  (group marketing)
                                                      |-- marts/finance    (group finance)
                                                      '-- marts/semantic_layer (MetricFlow)
```

## 0. Check these first (they can sink the demo)

| Risk | Why it matters | Action |
|---|---|---|
| Where dbt runs | Fivetran Transformations runs dbt **2.0.19 (Fusion)** with a Fivetran-managed `.fivetran/profiles.yml` (target `prod`, schema `ACME_PROJECT`). Its run log hides Fusion error text. | Reproduce failures locally on the same dbt version. On Fivetran, `--debug` is accepted and `--log-level` is rejected. |
| Git sync lag | Fivetran pulls from GitHub periodically. A run started right after a push can still use the old commit. | After a push, check the line numbers in the run log, or wait for the sync before you re-run. |
| Versioned models | `dim_customers` and `fct_subscriptions` are versioned (`v: 1`) and aliased to the plain table name. Refs must be `ref('dim_customers', v=1)`. Fusion also creates a "latest version pointer" view with the model name, which collides with the alias (error `dbt1005`). | `latest_version_pointer: {enabled: false}` is set in `shared_schema.yml`. Do not remove it. |
| dbt State | Unverified on Fivetran Transformations. On the dbt platform it is a billed feature with a 30-day trial and needs a dbt account. `dbt state explain` needs dbt v2.0+. | Rehearse it on the platform. If it is not available, use section 2.4.3 as the fallback. |
| Semantic Layer | Not yet run end to end (`dbt sl validate`, `dbt sl query`) on this Snowflake. The YAML uses the legacy spec, so Fusion prints a `SemanticModelDeprecated` warning (not an error). The Semantic Layer APIs need a Starter, Enterprise or Enterprise+ plan. | Run `dbt sl validate` on the platform before the demo. If asked, say migration is one `dbt-autofix` command. |
| Contract timing | A failed contract stops the model before it replaces the table, and skips everything downstream. It is not a compile-only check. | Say "stops before the table is replaced". |
| `ACCOUNTADMIN` | An engineering manager will likely object. | Local dbt uses the least-privilege `DBT_DEV_ROLE` (user `DBT_DEV`). Check which role the Fivetran job's profile uses before the demo. |
| Trial clocks | The Fivetran account is a trial (about 15 days left on Dec 14), and dbt State has its own 30-day trial. | Confirm both are active on Dec 22. |
| Email hashing | `customers.email` is hashed in Fivetran. Until the historical re-sync finishes, previously synced email is NULL. | Check `SELECT email FROM FIVETRAN.POSTGRES_STAGING.CUSTOMERS LIMIT 5` before the demo. |
| Freshness | `_fivetran_synced` only advances when a row changes. | Run part A of `seed/neon_demo_day.sql` and sync that morning. |

## 1. One-time setup

### 1.1 Neon
1. No publication or replication slot is needed. The connector (`postgres`) uses **Query-Based incremental sync** with **Capture Deletes** on, which records deletes as soft deletes (`_fivetran_deleted`).
2. Run the seed below (same as `seed/neon_seed.sql`). It only drops and recreates a schema called `staging`. Every table has a primary key, and all five live in that schema.
3. Re-running the seed is safe. It recreates the `staging` schema, and the next Fivetran sync picks the tables up. If the tables are not shown in the connector, use **Reload schema**.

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
Connection `postgres` (Neon, Query-Based sync, Capture Deletes on) syncs every 6 hours. The source schema `staging` lands in Snowflake as `FIVETRAN.POSTGRES_STAGING` (the destination schema is `<connection>_<source schema>`).
1. Open the connector > **Schema** tab. Select the `staging` schema and its five tables (`customers`, `campaigns`, `subscriptions`, `invoices`, `payments`). If it is missing, use **Reload schema** first.
2. On `staging.customers`, `email` is set to **Hashed**. Changing this triggers a historical re-sync. Until it finishes, previously synced email is NULL, so wait for it before the demo.
3. Run a sync, then confirm the landing schema in Snowflake:
```sql
SELECT table_schema, table_name
FROM FIVETRAN.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'POSTGRES_STAGING' ORDER BY 2;
```
You should see five tables. Verified baseline: 5 campaigns, 60 customers, 521 invoices, with no `_fivetran_deleted` rows. If the schema name ever differs, change `raw_schema` in `dbt_project.yml`.
4. Add Fivetran's IPs to Neon's IP Allow list if you use one.

### 1.2.1 Fivetran Transformations job ("Acme dbt build")
- Command: `dbt build`. The job builds into `FIVETRAN.ACME_PROJECT`.
- To debug, temporarily use `dbt build --debug` and then restore `dbt build`. Fivetran rejects `--log-level`.
- Last good run: 74 of 74 steps (12 models, 62 tests, 2 warnings) in about 23 seconds.
- Fusion errors are hidden in the Fivetran log. Reproduce them locally.

### 1.3 Snowflake and dbt (local)
Local dbt runs on your Mac with dbt 2.0.19, the same version as Fivetran. Never commit `profiles.yml`, `.user.yml` or any `.p8` key.
- **Auth pitfalls:** you sign in to Snowflake with Google, so your own user has no usable password (`390100 Incorrect username or password`). Your user name is lowercase, and key-pair auth fails with `JWT_TOKEN_INVALID_USER_IN_ISSUER` because the driver upper-cases the user in the JWT. The fix is a dedicated upper-case service user.
- **Service user:** `DBT_DEV` with role `DBT_DEV_ROLE`. Grants: USAGE on `COMPUTE_WH` and `FIVETRAN`, CREATE SCHEMA on `FIVETRAN`, and USAGE plus SELECT (all and future tables) on `FIVETRAN.POSTGRES_STAGING`. It uses the public key you registered, and the private key stays in `~/.snowflake/rsa_key.p8`.
- **`~/.dbt/profiles.yml`:**
```yaml
starter_project:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: benvzev-fg31696
      user: DBT_DEV
      private_key_path: ~/.snowflake/rsa_key.p8
      role: DBT_DEV_ROLE
      warehouse: COMPUTE_WH
      database: FIVETRAN
      schema: DBT_TC_DEV
      threads: 4
```
- Run `dbt deps` and then `dbt build`. Use `dbt build`, or `--select +dim_customers+`, not `--select dim_customers` alone, because the upstream staging models must exist in `DBT_TC_DEV`.
- Do not add a second `profile:` line to `dbt_project.yml` (error `dbt1059`).
- `dbt_projects_profiles.yml` and `profiles.yml.example` show as deleted in your working tree. Restore them with `git checkout -- dbt_projects_profiles.yml profiles.yml.example` unless the deletion was intentional.
- On the dbt platform (optional): connect the repo, create a Production environment and a job (`dbt source freshness` then `dbt build`), and a CI job with `dbt build --select state:modified+`. Enable dbt State on the environment if your account has it.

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
FROM FIVETRAN.POSTGRES_STAGING.PAYMENTS WHERE _fivetran_deleted;
SELECT customer_id, email FROM FIVETRAN.POSTGRES_STAGING.CUSTOMERS LIMIT 5;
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
Run these in dbt platform Studio or the Cloud CLI. They have not yet been run against this Snowflake, so rehearse them first. If `dbt sl` is unavailable, show `semantic_models.yml` and `metrics.yml`, and the same numbers from the Snowflake mart tables. dbt Core users: replace `dbt sl` with `mf`, and `--order-by` with `--order`.
```bash
dbt sl validate
dbt sl query --metrics total_recognized_revenue,net_revenue,active_arr,customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio
dbt sl query --metrics customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio --group-by customer__acquisition_channel
dbt sl query --metrics net_revenue --group-by metric_time__month --order-by metric_time__month
dbt sl query --metrics net_revenue,active_subscription_count --group-by customer__plan_tier
```
Baseline from the seed data (before any live deletes):

Verified in Snowflake after the Fivetran run (recognized revenue 498,100, refunds 9,600, 521 invoices, active ARR 646,800 across 60 customers).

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

- **"Why is this running on ACCOUNTADMIN?"** It is not. Local dbt uses `DBT_DEV_ROLE` (user `DBT_DEV`) with key-pair auth and only the grants it needs. Say what the Fivetran job's role is, after you have checked it.
- **"Is dbt State or the Semantic Layer included in the plan?"** Not necessarily. dbt State is billed after a 30-day trial. The Semantic Layer APIs need a Starter, Enterprise or Enterprise+ plan. Say what you have verified and what is a rehearsal item.
- **"Why did the build fail with no message on Fivetran?"** Fusion errors are hidden in that run log. The cause was a latest-version-pointer collision with the alias, found by running the same dbt version locally. It is fixed in config.

## 5. The three things I need from the company (out of role)
1. **A named owner per shared model, and an agreed contract process.** Finance and Marketing each name an owner for `core_data` (`dim_customers`, `fct_subscriptions`) and for the metric definitions. Any breaking change goes through a new version with a `deprecation_date`, and nobody edits a contract-enforced column in place. Without owners, the contract failure becomes an argument instead of a safeguard.
2. **Least-privilege access and a service identity.** A dedicated Snowflake role and key-pair service user for dbt (not a person's SSO login, not `ACCOUNTADMIN`), and the same for the Fivetran destination. Include a decision on PII: who may see raw email, and who sees only the hashed value.
3. **A decision on platform scope, and one real pilot.** Confirm which dbt and Fivetran plan (Transformations or the dbt platform, with dbt State and the Semantic Layer) the company will buy, and pick one live Finance report for a two-week pilot, with a baseline for run time and cost, so the compute and metric claims are measured on your data and not on mine.

## 6. Fallback
Record a full run beforehand. Keep screenshots of the contract error, the Explain tab, and the metric output.
