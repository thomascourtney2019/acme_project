# Acme Co. demo runbook (December 22)

## 0. Check these first (they can sink the demo)

| Risk | Why it matters | Action |
|---|---|---|
| dbt plan | Cross-project `ref()` needs Enterprise or Enterprise+. The Semantic Layer APIs need Starter or above. | Confirm your account today. No Enterprise: use `local_fallback/` and say it is not Mesh. |
| Release track | These YAML files use the legacy Semantic Layer spec, because cross-project refs are not supported in the latest spec. | Use a dbt v1 (non-Fusion) track and run `dbt sl validate` early. |
| `ACCOUNTADMIN` | Your profile uses it. An engineering manager will likely object. | Create a least-privilege `TRANSFORMER` role, or name it as a sandbox shortcut. |
| Freshness | `_fivetran_synced` only advances when a row changes. | Run part A of `seed/neon_demo_day.sql` and sync that morning. |

## 1. One-time setup

### 1.1 Snowflake key-pair
```bash
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes-256-cbc -inform PEM -out rsa_key.p8
openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
```
```sql
ALTER USER <dbt_user> SET RSA_PUBLIC_KEY='<public key body, no header or footer>';
```
Never commit `rsa_key.p8`.

### 1.2 Neon
1. Settings > Logical Replication > Enable. This cannot be undone and restarts computes.
2. Run `seed/neon_seed.sql`.
3. Create the publication and slot:
```sql
CREATE PUBLICATION fivetran_pub FOR TABLE
  marketing.customers, marketing.campaigns,
  finance.subscriptions, finance.invoices, finance.payments;
SELECT pg_create_logical_replication_slot('fivetran_slot', 'pgoutput');
```
Re-running the seed drops the tables, so drop and recreate the publication afterwards.

### 1.3 Fivetran
- PostgreSQL connector, using Neon's **direct** host (not the `-pooler` one).
- Incremental sync: logical replication, slot `fivetran_slot`, publication `fivetran_pub`.
- Destination database `FIVETRAN`, schema prefix `neon`, Fivetran naming.
- Sync mode: soft delete.
- Schema tab: **hash `marketing.customers.email` before the first sync.**
- Add Fivetran's IPs to Neon's IP Allow list if you use one.
- Expected schemas: `FIVETRAN.NEON_MARKETING` and `FIVETRAN.NEON_FINANCE`. If yours differ, change the `*_raw_schema` vars.

### 1.4 dbt platform
1. Push this folder to Git. Create two projects, with project subdirectory `marketing_foundation` and `finance_ops`.
2. Enter the connection and key-pair credentials in each.
3. In `marketing_foundation`, create a **Production** environment and a job:
   `dbt source freshness` then `dbt build`. Run it successfully once.
4. Only then open `finance_ops`, or its cross-project ref will not resolve.
5. Give `finance_ops` its own Production job, then configure the Semantic Layer on it.
6. Add a CI job to each project (compare to Production, defer on):
   `dbt build --select state:modified+`

## 2. Live steps

### 2.1 Ingestion (Fivetran)
Show the sync, the hashed email, and then run part B (delete) or C (new column) of `neon_demo_day.sql`.
```sql
SELECT payment_id, _fivetran_deleted, _fivetran_synced
FROM FIVETRAN.NEON_FINANCE.PAYMENTS WHERE _fivetran_deleted;
SELECT customer_id, email FROM FIVETRAN.NEON_MARKETING.CUSTOMERS LIMIT 5;
```
Schema evolution lands the column in raw only. It reaches marts when someone adds it on purpose.

### 2.2 Upstream (marketing_foundation)
```bash
dbt deps
dbt source freshness
dbt build
```
A successful Production job run publishes the manifest that downstream refs read.

### 2.3 Downstream (finance_ops)
```bash
dbt deps
dbt source freshness
dbt build
dbt ls --select +fct_finance_revenue
```
In Explorer, show lineage crossing from Marketing into Finance.

### 2.4 Breaking change, stopped by the contract
In `marketing_foundation`, on a branch, edit `dim_marketing_customers.sql`:
```sql
-- from
customers.customer_id::number(38,0) as customer_id,
-- to
customers.customer_id::varchar as customer_id,
```
```bash
dbt build --select dim_marketing_customers
```
Expected: `This model has an enforced contract that failed`, with `customer_id` shown as a data type mismatch. The model is not replaced. Revert:
```bash
git checkout -- models/marts/dim_marketing_customers.sql
```
If asked how to ship it for real: publish `v: 2` next to `v: 1`, set a `deprecation_date` on v1, and let consumers migrate.

### 2.5 Safe change with Slim CI
Add to the final select of `dim_marketing_customers.sql` (add a comma after `is_active`):
```sql
date_trunc('month', customers.signed_up_at)::date as signup_month
```
Add under `columns:` in `mart_schema.yml`:
```yaml
      - name: signup_month
        data_type: date
```
dbt Core CLI: get the production artifacts **before** making the edit.
```bash
# on main
dbt compile --target prod --target-path prod_artifacts
# on the branch, after editing
dbt ls    --select state:modified+ --state ./prod_artifacts
dbt build --select state:modified+ --defer --state ./prod_artifacts
```
In dbt platform, deferral is configured in the CI job and the Cloud CLI, so open a pull request and show the CI run.

Notes:
- In true Mesh, marketing CI builds marketing only. Finance picks up the change on its next production run.
- A modified incremental model builds in full in an empty CI schema. `dbt clone` first avoids that.

### 2.6 Only rebuild what has new data
```bash
# previous run: keep its sources.json
dbt source freshness
cp target/sources.json prod_artifacts/
# change a row in Neon, sync in Fivetran, then
dbt source freshness
dbt build --select source_status:fresher+ --state ./prod_artifacts
```
`prod_artifacts/` also needs a `manifest.json` from section 2.5.

### 2.7 One metric definition
Run in `finance_ops` (dbt Core users: replace `dbt sl` with `mf`, and `--order-by` with `--order`).
```bash
dbt sl validate
dbt sl query --metrics net_revenue,arr,cac,cac_payback_months,ltv_to_cac_ratio
dbt sl query --metrics cac,cac_payback_months,ltv_to_cac_ratio --group-by customer__acquisition_channel
dbt sl query --metrics net_revenue --group-by metric_time__month --order-by metric_time__month
dbt sl query --metrics net_revenue,active_subscription_count --group-by customer__plan_tier
```
Baseline from the seed data (before any live deletes):

| Net revenue | ARR | CAC | CAC payback | Realized LTV:CAC |
|---|---|---|---|---|
| 488,500 | 646,800 | 3,660 | 5.2 months | 1.67 |

| Channel | CAC | Payback (months) | LTV:CAC |
|---|---|---|---|
| content | 900 | 1.3 | 5.26 |
| partner | 1,200 | 1.7 | 4.19 |
| paid_search | 3,600 | 6.2 | 2.09 |
| paid_social | 5,400 | 7.1 | 1.29 |
| events | 7,200 | 9.5 | 0.87 |

**Line for the economic buyer:** "Events has not yet earned back its spend; content has, five times over. Finance and Marketing now see the same number." These are synthetic figures, so present them as an illustration.

Definitions to state if asked: CAC is paid-acquired customers only. LTV is realized to date at an assumed 80% gross margin, not a forecast. Plan tier is the current plan. Grouping CAC by `metric_time` cohorts on signup date, while revenue uses invoice date.

## 3. Suggested 60 minutes
| Min | Segment |
|---|---|
| 0-5 | Intros, confirm each persona's concern |
| 5-10 | Problem: Finance and Marketing disagree on CAC |
| 10-18 | Fivetran ingestion |
| 18-30 | Mesh reuse and contract failure |
| 30-35 | Slim CI |
| 35-43 | Semantic Layer and the channel table |
| 43-48 | ROI, customer proof, next step (e.g. 2-week pilot on one Finance report) |
| 48-52 | Your three asks of the company (out of role) |
| 52-60 | Buffer and feedback |

## 4. Likely objections
- **"Does this stop full rebuilds?"** It reduces them. Views are cheap, the revenue fact writes only changed rows, and CI builds only what changed. The fact still scans its inputs, and the unit economics table rebuilds fully.
- **"Why a row hash instead of a timestamp filter?"** Deleted payments and attribution changes do not advance a finance timestamp. At larger volume, move to a watermark or microbatch with a periodic reconcile.
- **"Is hashed email anonymous?"** No. It is pseudonymous and can be matched against known addresses. Restrict raw access, and note that customer names are still exposed in the public model.
- **"Do AI agents get the same numbers?"** They do when they query through the Semantic Layer (APIs or dbt MCP server). Raw SQL against tables bypasses it.

## 5. Fallback
Record a full run beforehand. Keep screenshots of the contract error, the CI run, and the metric output.
