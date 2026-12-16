# Technical Q&A and objection handling (10-15 min)

Principle: acknowledge, answer with one fact and one demo reference, then ask what matters to them. Never disparage; verify any competitor claim before the call.

## "Why not run dbt inside Snowflake (dbt Projects on Snowflake)?"
- Snowflake runs dbt Core projects natively, with Tasks scheduling and Snowsight lineage. Its docs say dbt platform projects are not supported there.
- Answer: it is a good execution option for teams that want everything inside Snowflake. dbt platform adds the development and governance layer across warehouses: Studio IDE, Catalog, CI, Semantic Layer, hosted docs. They can coexist.
- Ask: do you need one workflow across more than one warehouse, or more than the run engine?
- Do not claim Fusion (dbt 2.0) support there; not confirmed.

## "Why not Snowflake Dynamic Tables?"
- Dynamic tables use a target lag, which is a staleness target, not a refresh interval. dbt can also materialize them.
- Answer: complementary. Use them where continuous freshness matters; dbt still owns tests, contracts, docs, lineage and review. Our incremental models here show explicit, testable logic and soft-delete handling.

## "Why not Databricks (Lakeflow / Spark Declarative Pipelines)?"
- Databricks recommends Lakeflow pipelines for most ETL, and also supports dbt as a task in Lakeflow Jobs.
- Answer: if they are Databricks-first, dbt runs there too with dbt-databricks. The real question is who owns transformations: SQL-first analytics engineers usually want dbt's tests, contracts and portability. Do not claim Databricks cannot do lineage; Unity Catalog does.

## "Why Fivetran plus dbt rather than custom pipelines?"
- Fivetran removes extract/load maintenance and gives `_fivetran_synced`, deletes capture and schema drift handling; dbt turns that into tested, versioned models.
- Demo reference: modules B and C.

## Security and governance
- Auth: key-pair for the service user, role-scoped (`DBT_DEV_ROLE`); no credentials in the repo.
- PII: `customers.email` hashed in Fivetran.
- Governance: model groups, public/protected access, enforced contracts, versioned shared models. One project today; it can split into a multi-project Mesh later without changing the contracts (cross-project refs need dbt platform Enterprise).
- Audit: git history, PRs, CI, run artifacts.

## "Is incremental risky? What if data arrives late or is deleted?"
- Watermark on `_fivetran_synced` with lookback, merge on key, soft-delete post-hook, `--full-refresh` as escape hatch; reconciliation tests compare incremental to source.
- Tested on a DuckDB copy (81/81 tests, full-refresh rebuild identical). Not yet on Snowflake.

## Cost and adoption
- Ask for their warehouse spend and run times first. Incremental cuts rows processed; show rows rewritten per scenario from the test results.
- Adoption: start with one domain (Finance), 30-day POC with success criteria.

## "What would you do in the first 30 days?"
Week 1 discovery and access; weeks 2-3 build one shared model and one metric with tests; week 4 CI and readout.
