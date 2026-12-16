# Acme Co. demo runbook (December 22)

One dbt project, `shared_architecture`, serves Marketing and Finance. Fivetran lands Neon Postgres into Snowflake (`FIVETRAN.POSTGRES_STAGING`).

```
Neon  --Fivetran-->  raw tables  -->  staging  -->  shared (core_data, public, contracts)
                                                      |-- marts/marketing  (group marketing)
                                                      |-- marts/finance    (group finance)
                                                      '-- marts/semantic_layer (MetricFlow)
```

> **Living document.** Last verified: **2026-12-14** on dbt 2.0.19 (Fusion), macOS x86_64, Snowflake. Status words used below: **Verified** (ran on the real stack), **Test copy** (ran on a DuckDB stand-in only), **Not run**. When you run something, update its status and the change log at the end (see "Keeping this current").

## Contents
1. [Command reference](#command-reference)
2. [Where each command runs](#where-each-command-runs)
3. [Names, schemas and roles](#names-schemas-and-roles)
4. [Troubleshooting](#troubleshooting)
5. [Tooling in this repo](#tooling-in-this-repo)
6. [Keeping this current](#keeping-this-current)
7. Demo material: checks (section 0), setup (1), script (2), timing (3), objections (4), the three asks (5), fallback (6), and the [change log](#change-log) at the end.

## Command reference

### Setup (once per machine)
```bash
./setup.sh                      # creates .venv with Jupyter, pandas and the Snowflake connector
./setup.sh --with-metricflow    # optional: also creates .venv-mf with the `mf` command
source .venv/bin/activate
jupyter lab notebooks/dbt_demo_walkthrough.ipynb    # pick the "Acme dbt demo" kernel
```
Prerequisites: dbt 2.0.x on your PATH, `~/.dbt/profiles.yml` (section 1.3), and your private key at `~/.snowflake/rsa_key.p8`. Optional environment variables for the Snowflake cells: `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, `SNOWFLAKE_PRIVATE_KEY_PATH`, `SNOWFLAKE_ROLE`, `SNOWFLAKE_WAREHOUSE`. Never commit keys, `profiles.yml`, `dbt_cloud.yml` or `.user.yml`.

### dbt commands (run from the repo root)
| Command | What it does | Expected result | Status |
|---|---|---|---|
| `dbt --version` | Confirms the engine | `dbt 2.0.19` | Verified |
| `dbt debug` | Tests the Snowflake connection | "All checks passed", about 3 s | Verified |
| `dbt deps` | Installs packages | `dbt_utils` 1.4.2 | Verified |
| `dbt parse` | Validates the project | Passes with 1 warning, `SemanticModelDeprecated` (cosmetic) | Verified |
| `dbt ls --select +mart_finance_revenue` | Lineage as a list | Staging, both shared models, the mart, and tests | Verified |
| `dbt ls --select group:core_data` | The shared layer | `dim_customers` v1, `fct_subscriptions` v1 and their tests | Verified |
| `dbt source freshness` | Checks the 5 raw tables | 5 sources pass, writes `target/sources.json` | Verified |
| `dbt build` | Builds and tests everything | 74 of 74 steps (12 models, 62 tests) in about 15 s | Verified (local and on Fivetran) |
| `dbt show --select dim_customers --limit 5` | Previews rows | 5 rows, email shown as a hash | Verified |
| `dbt build --select dim_customers+` after the contract edit (section 2.3) | Shows the contract stopping a bad change | **Exit 1 is correct.** `dim_customers` fails (`NUMBER` vs `VARCHAR`), 45 steps are skipped | Verified |
| `dbt compile --target-path prod_artifacts` | Saves the "production" state | 74 of 74 | Verified |
| `dbt ls --select state:modified+ --state ./prod_artifacts` | What Slim CI would build | `dim_customers`, its 4 downstream marts and their tests | Verified |
| `dbt ls --select source_status:fresher+ --state ./prod_artifacts` | Branches with new data | **Empty unless Neon changed and Fivetran synced** | Verified (empty) |
| `dbt build --select state:modified+ --defer --state ./prod_artifacts` | Real Slim CI run | Needs production tables to defer to | Not run |
| dbt State and `dbt state explain` | Skips models that are up to date | Needs the dbt platform (billed feature, 30-day trial) | Not run |

### Semantic Layer (metrics)
Two routes. Use one.
| Route | Command | Needs | Status |
|---|---|---|---|
| dbt platform | `dbt sl validate`, `dbt sl query --metrics ...` | A connected platform project on a Starter, Enterprise or Enterprise+ plan, `~/.dbt/dbt_cloud.yml`, and a `dbt-cloud: project-id:` block in `dbt_project.yml` | Failed locally with `Missing project in dbt_cloud.yaml` (no project connected) |
| Self-hosted | `mf validate-configs`, `mf query --metrics ...` from `.venv-mf` | `./setup.sh --with-metricflow`. The notebook installs it, and builds `target/semantic_manifest.json` with dbt Core | Test copy (matches the baseline). Not yet run on Snowflake |

Baseline (synthetic seed): recognized revenue 498,100, net revenue 488,500, active ARR 646,800, CAC 3,660, payback 5.19 months, LTV:CAC 1.67. Channel table is in section 2.5.

### Snowflake checks (run in Snowsight)
```sql
-- Raw landing (Fivetran): expect 5 tables
SELECT table_name FROM FIVETRAN.INFORMATION_SCHEMA.TABLES WHERE table_schema = 'POSTGRES_STAGING' ORDER BY 1;
-- Deletes captured
SELECT payment_id, _fivetran_deleted, _fivetran_synced FROM FIVETRAN.POSTGRES_STAGING.PAYMENTS WHERE _fivetran_deleted;
-- Hashed email
SELECT customer_id, email FROM FIVETRAN.POSTGRES_STAGING.CUSTOMERS LIMIT 5;
-- Finance baseline (use DBT_TC_DEV for local builds, ACME_PROJECT for the Fivetran job)
SELECT SUM(recognized_revenue), SUM(refund_amount), COUNT(*) FROM FIVETRAN.ACME_PROJECT.MART_FINANCE_REVENUE;
```
Expected finance baseline: 498,100, 9,600 and 521 invoices.

### Selecting models safely
- `dbt build` builds everything. Use it when unsure.
- `dbt build --select dim_customers` alone fails in a fresh schema, because the staging models it reads do not exist yet. Use `--select +dim_customers+` (upstream and downstream) or `--select dim_customers+` after a full build.
- `state:modified+` and `source_status:fresher+` need `--state ./prod_artifacts` (see the table above).

### Incremental loads and freshness

```bash
dbt source freshness                                          # per-table limits in models/staging/sources.yml
dbt build --select mart_finance_revenue fct_subscriptions     # loads only rows Fivetran re-synced
dbt build --full-refresh --select mart_finance_revenue fct_subscriptions   # drift check, or after changing model logic
dbt build --select mart_finance_revenue --vars '{"incremental_lookback_hours": 0}'   # no safety window
```

Neon scripts: `seed/neon_incremental_batch.sql` (run one part, sync in Fivetran, then `dbt build`) and `seed/neon_schema_change.sql`. Each part lists the rows to expect. Details: `docs/schema_change_playbook.md`, `docs/incremental_test_results.md`. Status: **Test copy** (dbt Core 1.11, DuckDB). Not run on Snowflake, in the Fivetran job or on dbt 2.0. The first run after the merge rebuilds both incremental models once to back-fill the new columns.

## Where each command runs
| Place | What runs there | Notes |
|---|---|---|
| Your Mac, dbt 2.0.19 (Fusion) | Everything in the dbt table above | Profile `starter_project`, target `dev`, schema `DBT_TC_DEV` |
| Fivetran Transformations job "Acme dbt build" | `dbt build` on the same dbt version | Builds into `FIVETRAN.ACME_PROJECT`. `--debug` is accepted, `--log-level` is rejected. Fusion errors are hidden in its log, so reproduce failures locally. It pulls from GitHub periodically, so check line numbers in the log after a push |
| `.venv-mf` (dbt Core 1.11 and MetricFlow) | `mf` commands | Separate from dbt 2.0 so two `dbt` commands never share a PATH |
| dbt platform (optional) | `dbt sl`, dbt State, the Explain tab | Not connected yet |
| Fivetran | Ingestion: connection `postgres`, query-based sync every 6 hours, capture deletes on, email hashed | Neon schema `staging` lands in `FIVETRAN.POSTGRES_STAGING` |

## Names, schemas and roles
| Item | Value |
|---|---|
| Snowflake account | `benvzev-fg31696` |
| Database and warehouse | `FIVETRAN`, `COMPUTE_WH` |
| Raw schema | `POSTGRES_STAGING` (var `raw_schema`) |
| Local dev schema | `DBT_TC_DEV` |
| Fivetran job schema | `ACME_PROJECT` |
| dbt service user and role | `DBT_DEV`, `DBT_DEV_ROLE` (key-pair auth, upper-case user name) |
| Shared models | `dim_customers` v1, `fct_subscriptions` v1 (group `core_data`, public, contract enforced, always referenced with `v=1`) |

## Troubleshooting
| Symptom | Cause | Fix |
|---|---|---|
| `dbt1005 Cannot create latest version pointer` | A versioned model with an `alias` collides with the auto "latest" view | Keep `latest_version_pointer: {enabled: false}` in `shared_schema.yml` |
| `dbt1059 DuplicateConfigKey` | `profile:` appears twice in `dbt_project.yml` | Remove the duplicate |
| `390100 Incorrect username or password` | Google-SSO users have no password | Use the key-pair service user `DBT_DEV` |
| `390144 JWT token is invalid` | Lower-case user name in the key-pair issuer | Use the upper-case user `DBT_DEV` |
| `Object ... STG_NEON__... does not exist` | One model built without its upstream | `dbt build` or `--select +dim_customers+` |
| Fivetran job fails with no message | Fusion errors are hidden in that log | Reproduce locally with the same dbt version |
| Fivetran runs old code after a push | Git sync lag | Check line numbers in the log, or wait |
| Source tests fail right after a config change | Hashing triggers a re-sync, so rows are briefly empty | Wait for the sync and rerun |
| `Failed building wheel for cryptography` (maturin, cargo) | Intel Macs have no prebuilt wheel for the newest `cryptography` | Already handled: `requirements*.txt` cap it below 49 and `setup.sh` uses `--prefer-binary`. Rerun `./setup.sh` |
| `Missing project in dbt_cloud.yaml` (dbt1001) | `dbt sl` needs a dbt platform project | Use `mf` (`.venv-mf`) or connect a platform project |
| `Unable to load the semantic manifest` (mf) | `mf` reads `target/semantic_manifest.json`, which dbt 2.0 does not write | The notebook builds it with dbt Core. By hand: `.venv-mf/bin/dbt parse --target-path target_mf`, then copy that one file into `target/` |
| `AssertionError: Neither option is set up` | `.venv-mf` is missing | Rerun the cell (it installs), or `./setup.sh --with-metricflow` |
| Red cell with `[exit 1]` in section 4 of the notebook | The contract failure working as designed | Expected |
| Pylance "import could not be resolved" in VS Code | The editor is not using `.venv` | Python: Select Interpreter, choose `.venv`; pick the "Acme dbt demo" kernel |

More detail: `docs/notebook_run_review.md`.

## Tooling in this repo
| Path | Purpose |
|---|---|
| `notebooks/dbt_demo_walkthrough.ipynb` | The commands above in demo order, with a "Say" line for each. Edit models temporarily and always restore them |
| `.claude/skills/legacy-sql-to-dbt/` | Paste production SQL or Python and get a reuse, extend or build decision for this project |
| `.claude/skills/legacy-validation-notebook/` | Generates a notebook that compares a legacy query with its dbt model |
| `.claude/skills/dbt-demo-notebook/` | Rebuilds the demo notebook from `scripts/build_demo_notebook.py` (edit the script, not the notebook) |
| `requirements.txt`, `requirements-metricflow.txt`, `setup.sh` | Environment setup |
| `docs/notebook_run_review.md` | Findings from the first notebook runs |
| `seed/` | Neon seed, demo-day change script, Snowflake rehearsal seed |

## Keeping this current
- **When to update:** after any run that changes a result, any new error and fix, any change to a command, a number in the baseline, a schema or role name, or a plan or entitlement decision.
- **How:** change the row's Status and the "Last verified" date at the top, add a Troubleshooting row for any new error, and add a line to the change log. If a command changes, edit `.claude/skills/dbt-demo-notebook/scripts/build_demo_notebook.py` and rebuild the notebook, so the two stay in step.
- **Never record** credentials, tokens, key contents or customer data here.
- **Reviewers:** a Status of "Not run" or "Test copy" means unproven on the real stack. Treat it as open.

## 0. Check these first (they can sink the demo)

| Risk | Why it matters | Action |
|---|---|---|
| Where dbt runs | Fivetran Transformations runs dbt **2.0.19 (Fusion)** with a Fivetran-managed `.fivetran/profiles.yml` (target `prod`, schema `ACME_PROJECT`). Its run log hides Fusion error text. | Reproduce failures locally on the same dbt version. On Fivetran, `--debug` is accepted and `--log-level` is rejected. |
| Git sync lag | Fivetran pulls from GitHub periodically. A run started right after a push can still use the old commit. | After a push, check the line numbers in the run log, or wait for the sync before you re-run. |
| Versioned models | `dim_customers` and `fct_subscriptions` are versioned (`v: 1`) and aliased to the plain table name. Refs must be `ref('dim_customers', v=1)`. Fusion also creates a "latest version pointer" view with the model name, which collides with the alias (error `dbt1005`). | `latest_version_pointer: {enabled: false}` is set in `shared_schema.yml`. Do not remove it. |
| dbt State | Unverified on Fivetran Transformations. On the dbt platform it is a billed feature with a 30-day trial and needs a dbt account. `dbt state explain` needs dbt v2.0+. | Rehearse it on the platform. If it is not available, use section 2.4.3 as the fallback. |
| Semantic Layer | `dbt sl` runs on dbt platform and failed locally with `Missing project in dbt_cloud.yaml`. Use `mf` (`./setup.sh --with-metricflow`) or connect a platform project. `mf` matched the baseline on a test copy, but is not yet run on Snowflake. The YAML uses the legacy spec, so Fusion prints a `SemanticModelDeprecated` warning (not an error). The Semantic Layer APIs need a Starter, Enterprise or Enterprise+ plan. | Run `mf validate-configs` and the queries on your Snowflake before the demo, or connect a dbt platform project. See `docs/notebook_run_review.md`. |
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
`dbt sl` runs on dbt platform and needs a connected project (`dbt_cloud.yml` and a `dbt-cloud` block). Without one, use `mf` from `.venv-mf` (`./setup.sh --with-metricflow`). Rehearse on your Snowflake first. If `dbt sl` is unavailable, show `semantic_models.yml` and `metrics.yml`, and the same numbers from the Snowflake mart tables. dbt Core users: replace `dbt sl` with `mf`, and `--order-by` with `--order`.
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

### 2.6 Live agent contrast: raw tables vs governed metrics (about 10 minutes)

The point: the same question, asked of an agent with no governed layer and one with it. Do not claim the raw agent is always wrong. It can be right when its guess matches ours, and nothing guarantees that next time. Say what it assumed.

**Before you start (two Terminal windows, each with its own variables)**

| Window | Folder | Variables | Launch |
|---|---|---|---|
| Raw | `demo/agent_raw` | `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, `SNOWFLAKE_ROLE`, `SNOWFLAKE_WAREHOUSE`, `SNOWFLAKE_PRIVATE_KEY_PATH` | `claude` |
| Governed | `demo/agent` | `DBT_HOST=us1.dbt.com`, `MULTICELL_ACCOUNT_PREFIX=ww947`, `DBT_PROD_ENV_ID`, `DBT_TOKEN` | `MCP_TIMEOUT=120000 claude` |

Check `uvx --version`, `claude --version` and `python3 agent_raw/query.py "SELECT COUNT(*) FROM invoices"` in each window first. Use a fresh session for every question. Keep a recording of a good run of each step.

**Run of show**

| Min | Step | Window | Prompt (use this wording) | Expect |
|---|---|---|---|---|
| 0-2 | 1. Raw agent, defined question | Raw | `What was revenue per active customer in Q1 2026?` | A number plus its own assumptions. Often 1,975.86 (paid invoices, voids out, 29 customers). Read out what it assumed |
| 2-4 | 2. Raw agent, loose wording | Raw (fresh session) | `What was average revenue per customer last quarter?` | A different period or customer count. Today is December, so "last quarter" may mean Q3 or Q4. Compare with step 1 |
| 4-7 | 3. Lineage, then governed agent | Governed | `What was revenue per active customer in Q1 2026?` | 1,975.86, from the `revenue_per_active_customer` metric (57,300 / 29). It names `sales` and `active_customers` and says they are certified by Finance |
| 7-9 | 4. Governed agent, ungoverned question | Governed (fresh session) | `What was average revenue per customer?` | It says no governed metric matches and names the closest one (`revenue_per_active_customer`). It does not improvise |
| 9-10 | 5. Governed agent, the headline | Governed (fresh session) | `What were Q1 sales?` | 57,300 from `sales` over calendar Q1. Then repeat with `How much revenue did Acme book in the first quarter of 2026? Give me the total and the monthly split.` Expect 57,300 and 9,800 / 19,600 / 27,900 |

**Talk track**
- Step 1: "Same question, no definitions given. It picked one and told us what it assumed. That is good behavior. But who reviewed that choice, and who owns it?"
- Step 2: "Change the wording and the choice changes. Neal, this is the review burden: every question is a new definition."
- Step 3: "Here the definition is written once, in YAML, owned by Finance and reviewed in a pull request. The agent reads it. It does not write its own."
- Step 4: "When nothing governed matches, it stops and tells you the closest metric. It does not guess."
- Close: "Same number whoever asks, whatever the wording. That is what lets an agent go into production."

**Definitions the answers depend on (Q1 2026, demo data)**

| Definition of an active customer | Active | Revenue per customer |
|---|---|---|
| Paid or open invoice in the quarter (governed) | 29 | 1,975.86 |
| Any invoice in Q1, voids included | 30 | 1,910.00 |
| The `is_active` flag on the customer record | 55 | 1,041.82 |
| All customers | 60 | 955.00 |
| Signed up by Mar 31 and flagged active | 28 | 2,046.43 |

`dbt show --select active_customer_drift` prints this table. The "paid or open" rule is Acme Finance's policy in this demo, set up on purpose. Say so if asked.

**If something goes wrong**
- Governed agent says "Warehouse credentials not found" or "JWT token is invalid": the Semantic Layer credential or token link is broken. Switch to the recording and the local MetricFlow fallback.
- Governed agent cannot connect: check `/mcp`, the four `DBT_` variables and that `uvx` is on PATH. The hosted MCP server needs a paid dbt plan after the trial.
- Raw agent answers the same as the governed one: say so ("right this time, but it chose that itself") and run step 2.
- The service token and the encrypted key passphrase live in your password manager. The Semantic Layer credential needs an encrypted private key.

## 3. Suggested 60 minutes (discovery calls already happened)
| Min | Segment | What happens |
|---|---|---|
| 0-3 | Open and recap | Agenda, recap of discovery, ask for corrections (docs/DISCOVERY_RECAP.md) |
| 3-10 | Why it matters | Answer first, Marketing's result, validation elsewhere |
| 10-42 | Live in the product | 3 or 4 modules chosen by the room, interruptions welcome (docs/DEMO_PLAYBOOK.md) |
| 42-52 | ROI, risk and questions | Impact, ROI, alternatives and security (docs/OBJECTIONS.md) |
| 52-60 | Next step and feedback | Pilot, then out of role: three asks |

Pain to notebook section: slow pipelines -> 9 Incremental; schema drift -> 9 and contracts; siloed metrics -> metrics section; ownership and scale -> groups, access and contracts.

## 4. Likely objections
- **"Why one project and not one per team?"** One project is the fastest way to remove duplication. Groups and access modifiers keep ownership clear, and the project can be split into a multi-project Mesh later without changing the contracts.
- **"Does this stop full rebuilds?"** It reduces them. The revenue mart writes only changed invoices, and dbt State or Slim CI skip unchanged models. Views are cheap, and the customer-grain marts still rebuild in full when their inputs change.
- **"Why a row hash instead of a timestamp filter?"** Deleted payments and shared-model changes do not advance a finance timestamp. At larger volume, move to a watermark or microbatch with a periodic reconcile.
- **"Is hashed email anonymous?"** No. It is pseudonymous and can be matched against known addresses. Restrict raw access, and note that customer names are still exposed in the public shared model.
- **"Do AI agents get the same numbers?"** They do when they query through the Semantic Layer (APIs or the dbt MCP server). Raw SQL against tables bypasses it.

- **"Why is this running on ACCOUNTADMIN?"** It is not. Local dbt uses `DBT_DEV_ROLE` (user `DBT_DEV`) with key-pair auth and only the grants it needs. Say what the Fivetran job's role is, after you have checked it.
- **"Is dbt State or the Semantic Layer included in the plan?"** Not necessarily. dbt State is billed after a 30-day trial. The Semantic Layer APIs need a Starter, Enterprise or Enterprise+ plan. Say what you have verified and what is a rehearsal item.
- **"Why did the build fail with no message on Fivetran?"** Fusion errors are hidden in that run log. The cause was a latest-version-pointer collision with the alias, found by running the same dbt version locally. It is fixed in config.

## 5. The three things I need to succeed at dbt Labs + Fivetran (out of role)
The brief asks for these from the hiring company, after the role play ends. Edit the wording to your own priorities.
1. **One joint demo environment.** Always-on dbt platform and Fivetran trials with dbt State, the Semantic Layer and Mesh enabled, on a warehouse I control. Building this demo cost time on trial limits and unverified features.
2. **One technical story.** A clear map of what runs where across Fivetran Transformations, the dbt platform and Fusion, with product experts I can reach. Example: Fivetran hides Fusion error text, so a failure took local reproduction to diagnose.
3. **Proof and a pilot playbook.** Reference architectures, joint customer stories and success-criteria templates, so I can run pilots with my Sales Director.

## 6. Fallback
Record a full run beforehand. Keep screenshots of the contract error, the Explain tab, and the metric output.

## Change log
| Date | Change |
|---|---|
| 2026-12-14 | Runbook rewritten for the real stack: Query-Based Fivetran sync, `POSTGRES_STAGING`, local key-pair auth, Fusion notes |
| 2026-12-14 | Fixed `dbt1005` (latest version pointer), Fivetran job passed 74 of 74 |
| 2026-12-14 | Added skills, demo notebook, `setup.sh` and requirements. Fixed the Intel Mac `cryptography` build |
| 2026-12-14 | Notebook run: contract failure confirmed as designed. `dbt sl` needs dbt platform, so added the `mf` route (Test copy only) |
| 2026-12-15 | Added a `mesh/` Finance consumer test project (removed 2026-12-16) |
| 2026-12-15 | Incremental `fct_subscriptions` and `mart_finance_revenue` gated by Fivetran sync time, per-table freshness, new tests, Neon incremental and schema-change scripts. Test copy only |
| 2026-12-16 | Removed `mesh/`. Moved stale planning docs to `notes/`. Refreshed README |
| 2026-12-16 | Added section 2.6 (raw vs governed agent contrast), `demo/agent_raw`, and the `active_customers` and `revenue_per_active_customer` metrics. Semantic Layer credential rebuilt with an encrypted key |
