# Repo catalog (starting map, regenerate with `dbt ls`)

Project `shared_architecture`. Raw data: `FIVETRAN.POSTGRES_STAGING` (Fivetran connection `postgres`, Neon schema `staging`). Models build into `FIVETRAN.<schema>`: Fivetran job uses `ACME_PROJECT`, local dev uses `DBT_TC_DEV`.

| Layer | Model | Grain | Notes |
|---|---|---|---|
| staging | `stg_neon__customers` | one row per customer | email arrives hashed |
| staging | `stg_neon__campaigns` | one row per campaign | |
| staging | `stg_neon__subscriptions` | one row per subscription | |
| staging | `stg_neon__invoices` | one row per invoice | |
| staging | `stg_neon__payments` | one row per payment | refunds are `payment_status = 'refunded'` |
| shared | `dim_customers` (v1) | one row per customer | group `core_data`, public, contract, includes acquisition channel and cost |
| shared | `fct_subscriptions` (v1) | one row per subscription | group `core_data`, public, contract, includes `mrr_amount`, `arr_amount` |
| marts/marketing | `mart_marketing_attribution` | per customer attribution | |
| marts/marketing | `mart_campaign_performance` | per campaign | |
| marts/finance | `mart_finance_revenue` | one row per invoice | incremental merge, row hash, soft-delete post_hook |
| marts/finance | `mart_arr_retention` | ARR and retention | |
| marts/semantic_layer | `time_spine`, `semantic_models.yml`, `metrics.yml` | | metrics: `total_recognized_revenue`, `net_revenue`, `active_arr`, `customer_acquisition_cost`, `cac_payback_months`, `ltv_to_cac_ratio` |

Singular tests: `tests/assert_dim_customers_one_row_per_staged_customer.sql`, `tests/assert_revenue_reconciles_to_invoices.sql`.

Baseline numbers (synthetic seed): recognized revenue 498,100; net revenue 488,500; active ARR 646,800; 60 customers; 521 invoices.
