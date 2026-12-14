# acme_project

Acme Co. demo: Fivetran lands Neon Postgres into Snowflake, and one governed dbt project (`shared_architecture`) serves both Marketing and Finance.

- `models/staging/`: cleans Fivetran tables, filters `_fivetran_deleted`
- `models/shared/`: `dim_customers`, `fct_subscriptions`. Group `core_data`, `access: public`, enforced contracts
- `models/marts/marketing/` and `models/marts/finance/`: domain marts built only on the shared models
- `models/marts/semantic_layer/`: MetricFlow time spine, semantic models, metrics
- `seed/`: Neon seed script (and a Snowflake fallback for rehearsal)
- `DEMO_RUNBOOK.md`: setup and the live demo script

Start with `DEMO_RUNBOOK.md`.
