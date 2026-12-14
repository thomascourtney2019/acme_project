---
name: legacy-sql-to-dbt
description: Examine raw SQL or complex Python that runs in production today and decide how to implement it in this dbt project, either by reusing or extending an existing model or by building a new one. Use when someone pastes a legacy query, view, stored procedure or pandas script and asks how to move it into dbt.
---

# Legacy SQL or Python to dbt

Turn a production query or script into a recommendation for this dbt project (`shared_architecture`): reuse an existing model, extend one, or build new. Produce a decision memo first and code second. Never write code before the decision is explained.

## Inputs
- The legacy SQL or Python, pasted or as a file path.
- Optional: the table or report it feeds, its owner, and its refresh schedule.

If the input has no stated grain or consumer, infer them and say that you inferred them.

## Steps

1. **Read the legacy code and write down its anatomy.**
   - Sources: every table or file it reads, and which are raw (Fivetran landed) and which are already derived.
   - Grain: the one-row-per statement ("one row per invoice"). State it in a sentence.
   - Joins and their cardinality (1:1, 1:many). Flag any fan-out.
   - Filters, business rules, hard-coded constants and date logic.
   - Aggregations and metrics (what is a measure, what is a dimension).
   - Side effects: temp tables, deletes, updates, writes to other systems.
   - For Python: separate what is data shaping (translate to SQL) from what truly needs Python (statistics, ML, API calls).

2. **Inventory what already exists.** Do not guess. Run or read:
   - `dbt ls --resource-type model --output json --output-keys name,config,original_file_path` (or `dbt ls`)
   - `models/staging/sources.yml`, `models/shared/shared_schema.yml`, the `schema.yml` files under `models/marts/`, and `models/groups.yml`.
   - `references/repo_catalog.md` in this skill, as a starting map. It can be stale, so the repo wins.

3. **Map every part of the legacy code to the project's layers.**

   | Legacy element | Goes to | Rule |
   |---|---|---|
   | A raw table read | `source()` plus a `stg_neon__*` model | One staging model per source table. Rename, cast and hash only. No joins. |
   | Cleaned entity or fact used by more than one team | `models/shared/` | Group `core_data`, `access: public`, contract enforced, versioned. |
   | Team-specific shaping or a report | `models/marts/<team>/` | Reads from `shared` and staging with `ref()`. |
   | An aggregate such as revenue, CAC or ARR | A metric in `models/marts/semantic_layer/` | Define once, query through the Semantic Layer. |
   | A one-off check | `tests/` or a data test in YAML | Singular test for reconciliation. |

4. **Decide: reuse, extend or build.** Use this order and stop at the first that fits.
   1. **Reuse as is.** An existing model already has the grain and the columns. Recommend `ref()` to it. Name the model.
   2. **Reuse plus a mart.** The shared models cover the entities, and only the shaping is new. Build a new model in the right `marts/<team>/` folder that refs them.
   3. **Extend a shared model.** The shared model is almost right and one column is missing.
      - Adding a column is non-breaking: add it to the SQL and to the YAML with `data_type` so the contract passes.
      - Changing or removing a column, a type or the grain is breaking: add `v: 2` beside `v: 1`, set `deprecation_date` on v1, and tell consumers. Never edit a contracted column in place.
   4. **Build new.** Nothing existing has the grain. Say which layer it belongs in and why. If two or more teams would use it, it belongs in `shared`.
   5. **Do not migrate.** The logic belongs elsewhere (an API call, ML training). Say so and explain.

   Always state which rule decided it and what you checked. If two models partly overlap, say so and name the overlap. Duplicated logic is the main thing this project exists to remove.

5. **Choose the materialization.** `view` for light staging, `table` for shared models, `incremental` with `merge` for large facts. For incremental, name the unique key, the change-detection method (this project uses a row hash, not a timestamp watermark), and how deletes are handled (Fivetran soft deletes: `_fivetran_deleted`).

6. **Write the memo, then the code.** See the output format below. Code must follow the project conventions in the next section.

7. **Hand off to validation.** End by recommending the `legacy-validation-notebook` skill, naming the key columns and the legacy query file to compare.

## Project conventions the code must follow
- Reference data with `{{ source('neon', ...) }}` or `{{ ref('model') }}`. Shared models use the version form `{{ ref('dim_customers', v=1) }}`.
- Raw location comes from vars `raw_database` and `raw_schema` (currently `FIVETRAN` and `POSTGRES_STAGING`). Never hard-code them.
- Contracted models list every column with `data_type` in YAML.
- Every model has a primary key with `unique` and `not_null` tests. Add `relationships` tests to shared models for foreign keys.
- Versioned models keep `latest_version_pointer: {enabled: false}` and `alias` set to the plain table name. Do not remove it (dbt Fusion error `dbt1005`).
- Email is hashed at the source. Never select or expose raw email.
- No credentials, keys or profiles in the repo.

## Output format
Use these headings in this order.

1. **Summary.** One paragraph: the decision (reuse, extend, build or do not migrate) and the reason.
2. **What the legacy code does.** Sources, grain, joins, rules, outputs.
3. **Mapping table.** Each legacy element to the dbt model or layer, marked reuse, extend or new.
4. **Decision and rationale.** The rule from step 4 that decided it, and what you checked in the repo.
5. **Proposed changes.** For each file: path and full contents. Include SQL, YAML (columns, contract, tests) and any metric.
6. **Risks and open questions.** Fan-outs, behaviour differences (null handling, rounding, time zones, late data), and anything that must be confirmed with the owner.
7. **Next step.** Name the keys and the legacy query for the validation notebook.

## Cautions
- Do not copy legacy SQL as is. Re-express it on top of existing models so logic is not duplicated.
- Translate dialect-specific functions and check for silent behaviour changes (integer division, null ordering, string trimming, time zones).
- If you cannot run `dbt`, say which checks you did by reading and which you could not run.
