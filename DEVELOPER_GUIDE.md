# Developer guide

How this dbt project is built and how to work on it. For the review process, see [CONTRIBUTING.md](CONTRIBUTING.md).

## What this project does

Data flows in one direction:

```
Neon Postgres  ->  Fivetran  ->  Snowflake (FIVETRAN.POSTGRES_STAGING)  ->  dbt  ->  Semantic Layer  ->  BI tools and AI agents
```

dbt never connects to Neon. It reads the Snowflake copy that Fivetran maintains. The dbt Semantic Layer defines the business metrics once, so every tool and agent gets the same number.

## Layout

| Path | What it holds |
|---|---|
| `models/staging/` | One view per raw table (`stg_neon__*`), plus `sources.yml` with freshness and source tests. |
| `models/shared/` | Core models owned by Core Data: `dim_customers` and `fct_invoices` (public, contract enforced). |
| `models/marts/finance/` | `mart_finance_revenue`, Finance's semantic model, simple metrics and a unit test. |
| `models/marts/marketing/` | Marketing's mart. |
| `models/marts/semantic_layer/` | Derived metrics (`metrics.yml`), saved query (`saved_queries.yml`) and the time spine. |
| `models/groups.yml` | Group owners. |
| `tests/` | Singular tests that reconcile layers against each other. |
| `analyses/` | Queries that show how definitions drift. They build nothing. |
| `docs/` | Objection answers and the schema-change playbook. |
| `demo/` | Demo agents with their own rules. Not part of the dbt build. |
| `seed/` | SQL that loads and changes the synthetic Neon data. |

## Conventions

- **Layers:** staging cleans and renames, shared models hold facts and dimensions, marts add team-specific rules. Business definitions live in marts and the Semantic Layer, not in staging.
- **Naming:** `stg_<source>__<table>`, `dim_`, `fct_`, `mart_`. Columns are snake_case.
- **Casting:** staging and core models cast columns explicitly (for example `::varchar`, `::number(18,2)`). Models with `contract: enforced: true` must match their declared column names and types.
- **Groups and access:** every model has a group. Shared models are `public`. Staging and marts are `protected`.
- **Metrics:** simple metrics sit next to the model they read. Metrics built from other metrics go in `models/marts/semantic_layer/metrics.yml`. Every metric has a description and `owner` metadata. Certified metrics also carry `certified: true`.
- **Comments:** explain why a rule exists, in plain words.

## Environment

- **Warehouse:** Snowflake. Raw data is read from `FIVETRAN.POSTGRES_STAGING` (the `raw_database` and `raw_schema` vars in `dbt_project.yml`).
- **Profile:** `starter_project`, defined in your `profiles.yml`. Never commit credentials or private keys. Authentication uses a key pair.
- **dbt version:** `require-dbt-version: >=1.10.5, <3.0.0`. The project is developed with dbt Fusion. Use the v2 YAML spec: semantic models and metrics are written under the model's `semantic_model:` and `metrics:` keys. Legacy top-level `semantic_models:` blocks are ignored.
- **Local warning:** `dbt parse` prints `dbt1005: Skipping semantic manifest validation` when there is no `dbt_cloud.yml`. It is harmless. Metrics and saved queries are fully validated by the platform job.

## Everyday commands

```
dbt parse                         # fast syntax and config check
dbt build                         # models and tests in dependency order
dbt build --select +mart_finance_revenue   # a model and everything upstream of it
dbt test --select test_type:unit  # unit tests only
dbt source freshness              # check how recent each raw table is
dbt show --select active_customer_drift    # run an analysis without building it
```

## Testing

- **Source tests** (`sources.yml`): `unique` and `not_null` on each key, checked on live rows only (see Fivetran below).
- **Model tests:** `unique`, `not_null`, `relationships`, `accepted_values`, plus enforced contracts on public and Finance models.
- **Singular tests** (`tests/`): the layers must reconcile. Customers match staging, invoices match staging, payments match `fct_invoices`, and the Finance mart matches `fct_invoices`.
- **Unit test:** `test_recognized_revenue_rule` in `models/marts/finance/finance_schema.yml` guards the sales rule. Paid and open invoices count, void counts as zero.

Do not weaken a test to make a build pass. If a test fails, find out whether the data or the test is wrong, and say which.

## Fivetran specifics (read before touching sources or staging)

- **Sync mode is soft delete.** Fivetran adds a `_fivetran_deleted` column and keeps a flagged copy of a row when it is replaced or deleted. Every staging model filters `where coalesce(_fivetran_deleted, false) = false`. Do not remove that filter.
- **Source tests ignore flagged rows** for the same reason. A changed row legitimately appears twice in the raw table, once flagged as deleted.
- **Do not switch tables to history mode or Live mode.** History mode keeps every row version and replaces `_fivetran_deleted` with `_fivetran_active`, `_fivetran_start` and `_fivetran_end`, which breaks the staging filter and double counts. Live mode removes the `_fivetran_deleted` column.
- **Freshness** uses `_fivetran_synced`. The source default is warn at 24 hours and error at 72. The `campaigns` table has its own limits (error after 30 days) because it rarely changes. A table with no new changes keeps an old `_fivetran_synced` even when the sync is healthy.
- **Re-syncs rewrite rows,** reset `_fivetran_synced` and count toward Fivetran's monthly active rows. Avoid them unless needed.

## Metrics and expected values

Governed metrics: `sales`, `refunds`, `net_revenue`, `active_customers`, `revenue_per_active_customer`. Saved query: `q1_sales`.

Expected results on the demo data for Q1 2026 (January 1 to March 31):

| Question | Value |
|---|---|
| Sales | 57,300 |
| Sales by month | 9,800 / 19,600 / 27,900 |
| Sales by country | GB 19,300, US 28,500, DE 9,500 |
| Active customers | 29 |
| Revenue per active customer | 1,975.86 |

Invoices dated after March 31 do not change these. If a change moves a number, update `README.md` in the same pull request and say why.

`sales` is paid and open invoices with void left out, and does not subtract refunds. `active_customers` means at least one paid or open invoice in the period. It is not the `is_active` flag on the customer record.

## Things not to break

- The `_fivetran_deleted` filter in each staging model.
- The `recognized_revenue` rule in `mart_finance_revenue.sql`. The sales metric adds it up.
- The enforced contracts on `dim_customers`, `fct_invoices` and `mart_finance_revenue`.
- Group assignments and metric `owner` metadata.
- The demo agent rules in `demo/agent/CLAUDE.md` and `demo/agent_raw/CLAUDE.md`.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| `invalid identifier '_FIVETRAN_DELETED'` | A Fivetran table is in Live or history mode, or is mid re-sync. Check the sync mode in the Fivetran Schema tab. |
| Source `unique` test fails on a key | The test is counting flagged copies. Check that it filters on `_fivetran_deleted`. |
| `dbt source freshness` warns or errors | The table has not synced recently. Check the Fivetran sync history, or whether the source simply has no new rows. |
| `dbt1005` warning on parse | Harmless. No `dbt_cloud.yml` locally. |
| Agent returns "no matching metric" | Working as designed. The question has no governed metric. Ask for one of the five metrics, or have the owner add one. |
