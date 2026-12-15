# dbt Mesh in this repo

**What mesh is:** several dbt projects, owned by different teams, that build on each other's *public, contracted, versioned* models instead of copying logic.

## Where Acme is today

| Mesh principle | In this repo | Where |
|---|---|---|
| Groups and owners | `core_data`, `marketing`, `finance` | `models/groups.yml` |
| Access modifiers | Shared models `public`, staging and marts `protected` | `dbt_project.yml` |
| Contracts | Enforced on `dim_customers` and `fct_subscriptions` | `models/shared/shared_schema.yml` |
| Versions | `v: 1`, ready for a `v: 2` with a deprecation date | `models/shared/shared_schema.yml` |
| Multiple projects | **`mesh/finance_consumer`** (this folder), a second project | `mesh/finance_consumer/` |

The Fivetran job runs only the root project. Nothing in `mesh/` is part of it.

## The consumer project

`finance_consumer` owns one Finance data product, `finance_arr_by_channel`. It references the producer **only** through public models, by project name and version:

```sql
{{ ref('shared_architecture', 'dim_customers', v=1) }}
{{ ref('shared_architecture', 'fct_subscriptions', v=1) }}
```

Run it (from the repo root, with the same profile as the main project):

```bash
cd mesh/finance_consumer
dbt deps                                        # installs the producer (local package) and dbt_utils
dbt build --select +finance_arr_by_channel      # first time: builds the producer models too
dbt build --select finance_arr_by_channel       # afterwards: only the consumer
```

Expected: the table has one row per channel, and **active ARR sums to 646,800**, the same number as `mart_arr_retention` and the `active_arr` metric.

## Three ways to wire projects together

| | How | Needs | Status here |
|---|---|---|---|
| **1. One project with groups** | Everything in one repo, boundaries by group and access | Nothing extra | Live (the Fivetran job) |
| **2. Hybrid mesh, package dependency** | Consumer lists the producer in `packages.yml`, uses `ref('project', 'model', v=n)` | dbt Core, Fusion or dbt platform | **`mesh/finance_consumer`** |
| **3. True cross-project ref** | Consumer lists the producer under `projects:` in `dependencies.yml`; dbt platform's metadata service resolves refs, so the producer's code is not copied in and lineage spans projects | dbt platform **Enterprise or Enterprise+** | Not set up |

To move from 2 to 3, replace the consumer's `packages.yml` with:

```yaml
# dependencies.yml (dbt platform Enterprise)
projects:
  - name: shared_architecture
```

The `ref()` calls stay the same. Each project then deploys as its own job, and the producer must have run in a deployment environment so its public models exist.

## What is and is not enforced in route 2

- **Enforced:** the producer's contracts. If a change would alter `dim_customers`, the producer build fails before the consumer reads it.
- **Not enforced:** `public` versus `protected` across the package boundary. In a test, the consumer could still `ref` a protected staging model of the producer. Enforcing it needs route 3 (or code review). Treat "public models only" as a team rule until then.

## Verified

Tested on dbt Core 1.11 with a DuckDB copy of the project: 30 of 30 steps passed (producer models, producer tests, consumer model) and consumer ARR was 646,800. **Not yet run** on Snowflake, on dbt 2.0 (Fusion), or on dbt platform. Rehearse before Dec 22.
