# acme_project

Acme Co. demo: Fivetran lands Neon Postgres into Snowflake, and one governed dbt project (`shared_architecture`) serves both Marketing and Finance.

- `models/staging/`: cleans Fivetran tables, filters `_fivetran_deleted`
- `models/shared/`: `dim_customers`, `fct_subscriptions`. Group `core_data`, `access: public`, enforced contracts
- `models/marts/marketing/` and `models/marts/finance/`: domain marts built only on the shared models
- `models/marts/semantic_layer/`: MetricFlow time spine, semantic models, metrics
- `seed/`: Neon seed script (and a Snowflake fallback for rehearsal)
- `DEMO_RUNBOOK.md`: setup and the live demo script

Start with `DEMO_RUNBOOK.md`.

## Claude skills and demo notebook

| Path | Purpose |
|---|---|
| `.claude/skills/legacy-sql-to-dbt/` | Paste production SQL or Python; decides whether to reuse, extend or build a dbt model |
| `.claude/skills/legacy-validation-notebook/` | Generates a notebook that compares a legacy query with its dbt model |
| `.claude/skills/dbt-demo-notebook/` | Rebuilds the demo walkthrough notebook |
| `notebooks/dbt_demo_walkthrough.ipynb` | The dbt commands to run during the live demo |
