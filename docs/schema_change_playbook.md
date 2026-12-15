# Schema change playbook (Neon, Fivetran, dbt)

How a change in the source database travels through the stack, and where a person decides.
The Neon script is `seed/neon_schema_change.sql`.

## What happens by itself

| Step | Who | Result |
|---|---|---|
| 1. `alter table staging.customers add column industry ...` in Neon | You | Source changes |
| 2. Fivetran sync | Fivetran | Adds `INDUSTRY` to `FIVETRAN.POSTGRES_STAGING.CUSTOMERS` and fills it |
| 3. `dbt build` | dbt | **Passes unchanged.** Staging selects explicit columns, so the new column is ignored |
| 4. New table `staging.support_tickets` | Fivetran | Lands in raw. dbt ignores it until it is declared as a source |

Nothing downstream changes without a person opting in. That is the point: ingestion is automatic, the governed layer is deliberate.

## Opting in (a change to a public, contracted model)

Say Finance wants `industry` on the customer dimension. Do these in one pull request:

1. `models/staging/sources.yml`: add `- name: industry` under `customers`.
2. `models/staging/stg_neon__customers.sql`: select `industry` in the `source` CTE and add `trim(industry)::varchar as industry`.
3. `models/shared/dim_customers.sql`: select it and add `customers.industry::varchar as industry`.
4. `models/shared/shared_schema.yml`: add `- name: industry` with `data_type: varchar` under `dim_customers`.

Adding a documented column is **not a breaking change**, so v1 stays. Existing consumers do not select the new column.

What would be breaking, and needs `v: 2` with a deprecation date on v1: renaming or removing a column, or changing a type.

Do not make these edits before the Neon script has run and Fivetran has synced, or `dbt build` fails with a missing column.

## The incremental models and a schema change

`mart_finance_revenue` and `fct_subscriptions` use `on_schema_change: append_new_columns`, and their columns are pinned by contract. A new column in the model SQL must also be added to the contract YAML. The first run after a new column is added rebuilds every row once, which back-fills it. No `--full-refresh` is needed.

If you change the **logic** of an incremental model (not just add a column), run it once with `--full-refresh` so old rows follow the new logic:

```bash
dbt build --full-refresh --select mart_finance_revenue fct_subscriptions
```

## Freshness

`dbt source freshness` compares each table's newest `_fivetran_synced` with its own limits in `models/staging/sources.yml`: `invoices` and `payments` warn after 12 hours and error after 48, `subscriptions` 24 and 72, `customers` 48 and 168, `campaigns` 168 and 336.
`_fivetran_synced` only moves when a row changes, so a quiet table can warn even though the pipeline is healthy. Run `seed/neon_demo_day.sql` part A to touch every row before a demo.
