# acme_project

Demo for a dbt Labs + Fivetran solutions engineering panel. The story: employees at Acme Corp ask LLM agents "What were Q1 sales?" and different people get different numbers. This repo shows the fix: Fivetran lands the data, one governed dbt project turns it into shared models, and the dbt Semantic Layer gives every tool and agent the same answer (Q1 sales = 57,300).

## How the pieces fit

```
Neon Postgres  ->  Fivetran  ->  Snowflake (FIVETRAN.POSTGRES_STAGING)
                                      |
                           dbt project: shared_architecture
                                      |
     staging (4 views) -> shared core (2 tables) -> team marts (2 tables)
                                      |
                  Semantic Layer: sales, refunds, net_revenue, q1_sales
                                      |
               BI, reports, and Claude Code via the dbt MCP server
```

Fivetran runs the dbt build after each sync (job "Acme dbt build", target `prod`). A second job on the dbt platform ("Acme platform build") runs `dbt build` on `main`.

## The dbt project (`models/`)

| Layer | Models | Notes |
|---|---|---|
| Staging | `stg_neon__customers`, `stg_neon__campaigns`, `stg_neon__invoices`, `stg_neon__payments` | Views. One clean view per source table. Deleted rows (`_fivetran_deleted`) dropped. Sources in `staging/sources.yml` |
| Shared core | `dim_customers`, `fct_invoices` | Tables. Group `core_data`, `access: public`, enforced contracts. One owner, reused by every team |
| Marketing mart | `mart_campaign_performance` | Group `marketing`, `access: protected`. Built only on the shared core |
| Finance mart | `mart_finance_revenue` | Group `finance`, `access: protected`. One row per invoice. `recognized_revenue` counts paid and open invoices, not void |
| Semantic layer | `time_spine`, semantic model `finance_revenue`, metrics, saved query `q1_sales` | In `models/marts/semantic_layer/` and the finance schema file |

Metrics: `sales` (owner Finance, certified), `refunds`, `active_customers` (customers with a paid or open invoice in the period), and two derived metrics: `net_revenue` (sales minus refunds) and `revenue_per_active_customer` (sales divided by active customers). The saved query `q1_sales` is calendar Q1 2026, no grouping, so every consumer gets the same number.

Groups and owners are in `models/groups.yml`. YAML follows the latest spec (dbt Fusion / v2): semantic models and simple metrics sit under the model, derived metrics are top-level. The older `semantic_models:` and `metrics:` layout is ignored by Fusion.

Tests (`tests/`): invoices reconcile to staging, payments reconcile to `fct_invoices`, one dimension row per staged customer, and the Finance mart matches `fct_invoices`. Generic tests and contracts are in the schema files.

`analyses/q1_sales_drift.sql` shows how the same question drifts when each team writes its own SQL: 58,800 (voids included), 57,300 (paid and open), 55,500 (minus refunds), 82,700 (fiscal quarter from February). `analyses/active_customer_drift.sql` does the same for active customers: 29 (governed), 30, 55, 60 or 28, depending on the definition.

## Expected results

| Check | Value |
|---|---|
| Q1 2026 sales | 57,300 |
| By month | 9,800 / 19,600 / 27,900 |
| By country | GB 19,300, US 28,500, DE 9,500 |
| Q1 active customers / revenue per active customer | 29 / 1,975.86 |
| Platform counts after a build | 9 models, 4 sources, 36 tests, 5 metrics, 1 semantic model, 1 saved query, 3 groups |
| Focused lineage `+q1_sales` | 14 nodes |

Status: the values above were checked on a DuckDB copy. Confirm the counts and the Snowflake numbers on the dbt platform after the latest push.

## Running it

- **Platform:** push to `main`, then run "Acme platform build" in dbt (Orchestration, Run now).
- **Local:** copy a profile with Snowflake key-pair auth (the `DBT_DEV` service user). `profiles.yml` is git-ignored. Dev schema is `DBT_TC_DEV`; the Fivetran job writes `ACME_PROJECT`; platform production writes `ACME_PLATFORM`. Then `dbt deps` and `dbt build`.
- **Seeds:** `seed/neon_seed.sql` loads Neon. `neon_demo_day.sql`, `neon_incremental_batch.sql` and `neon_schema_change.sql` drive the live schema-change and incremental scenes. `snowflake_rehearsal_seed.sql` is a fallback for rehearsal.

## The Claude Code demo (`demo/agent/`)

Claude Code connects to the hosted dbt MCP server, which exposes only the Semantic Layer and metadata tools, so the agent cannot write its own SQL on raw tables.

1. Copy `.mcp.platform.json.example` to `.mcp.json` (not committed).
2. Set `DBT_HOST=us1.dbt.com`, `MULTICELL_ACCOUNT_PREFIX=ww947`, `DBT_PROD_ENV_ID` and `DBT_TOKEN` (a service token scoped to Semantic Layer Only plus Metadata Only). The account prefix goes in its own variable, not in the host.
3. From `demo/agent`, run `MCP_TIMEOUT=120000 claude`, then check `/mcp` shows `dbt` connected.
4. In two fresh sessions ask for Q1 sales in different words. Both should return 57,300.

`mcp.metricflow.json.example` and `mcp/metricflow_local_server.py` are a local MetricFlow fallback if the hosted server is slow. The hosted server needs a paid dbt plan after the trial. Never commit tokens.

## Other folders

| Path | Purpose |
|---|---|
| `docs/` | Likely objections and the schema-change playbook |
| `DEMO_RUNBOOK.md` | Setup history and the live demo script |
| `CONTRIBUTING.md`, `DEVELOPER_GUIDE.md`, `AGENTS.md` | How changes are reviewed, how the project is built, and the rules for AI agents |
| `notebooks/dbt_demo_walkthrough.ipynb` | The dbt commands to run during the demo |
| `.claude/skills/` | `legacy-sql-to-dbt`, `legacy-validation-notebook`, `dbt-demo-notebook` |
| `notes/` | Earlier planning docs (40-minute plan, playbook, discovery recap, test reviews). Kept for reference; some describe earlier model names |
| `legacy/` | Reserved for legacy SQL used with the conversion skills |

## Governance in one project

This is one project with groups, access modifiers and contracts, not dbt Mesh across projects. Teams own their marts and nobody rebuilds customers or invoices. The project can be split into a multi-project Mesh later without changing the contracts.
