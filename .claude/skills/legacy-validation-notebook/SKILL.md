---
name: legacy-validation-notebook
description: Create a Jupyter validation notebook that compares the output of a legacy production query with the output of the dbt model that replaces it (row counts, keys, nulls, totals, row-level differences, verdict). Use after migrating SQL to dbt, or when someone asks how to prove a dbt model matches what runs today.
---

# Legacy validation notebook

Build a notebook that lets anyone prove that a dbt model reproduces a legacy query, and shows exactly where it does not. This is the proof step after the `legacy-sql-to-dbt` skill.

## Inputs to collect
1. **Legacy query**: a single SELECT statement, saved to a file (for example `legacy/revenue.sql`). If it is a view or a script, extract the final SELECT. Strip a trailing semicolon.
2. **dbt relation**: fully qualified table, for example `FIVETRAN.ACME_PROJECT.MART_FINANCE_REVENUE`. Use `dbt show` or the target schema to confirm. Local dev builds into `FIVETRAN.DBT_TC_DEV`.
3. **Key columns**: the columns that identify one row (the grain). Ask if unclear. If the legacy query has no unique key, say so, and choose the closest set.
4. **Columns to ignore**: audit columns, load timestamps, anything the dbt model adds on purpose (for example `row_hash`).
5. **Tolerance**: absolute tolerance for numeric columns (default 0.01 for currency).

## Steps
1. Confirm the inputs. If a legacy query uses a different warehouse or database from the dbt relation, note it, because credentials use the `LEGACY_` prefix for that case.
2. Make sure the dbt model has been built in the target schema (`dbt build --select <model>`), otherwise the notebook compares nothing.
3. Generate the notebook:
   ```bash
   python .claude/skills/legacy-validation-notebook/scripts/make_validation_notebook.py \
     --name <short_name> \
     --legacy-sql <path/to/legacy.sql> \
     --dbt-relation <DB.SCHEMA.TABLE> \
     --keys <key1,key2> \
     --ignore-cols <optional,cols> \
     --tolerance 0.01 \
     --out notebooks/validate_<short_name>.ipynb
   ```
   The script uses only the Python standard library.
4. Tell the user how to run it: set the environment variables listed in the notebook's first cell (never commit them), start Jupyter, and run all cells. Install `snowflake-connector-python[pandas]`, `pandas` and `cryptography` if missing.
5. If you can run the notebook, run it and report the verdict table. If you cannot (no network or no credentials), say so plainly and do not claim the model matches.

## What the notebook checks
- Same columns on both sides, and which are missing.
- Row counts.
- Key uniqueness and nulls on both sides.
- Null counts per column.
- Totals of numeric columns within tolerance.
- Row-level comparison on keys: keys missing from dbt, extra keys in dbt, and per-column mismatch counts with samples.
- An optional warehouse-side `EXCEPT` check for tables too large for memory.
- A PASS or FAIL verdict and a sign-off table.

## Interpreting differences
Do not treat a FAIL as a bug in dbt automatically. Common legitimate causes:
- Rounding or type differences (increase tolerance only with the owner's agreement).
- Time zones and date truncation.
- Null handling and integer division.
- Late data, or the two queries running at different times (compare against a fixed cut-off).
- Soft deletes: the legacy query may still include rows Fivetran has marked `_fivetran_deleted`.
- Legacy bugs. Document them. The owner decides whether to reproduce or fix them.

Record each accepted difference in the sign-off cell with who accepted it.

## Cautions
- Never write credentials, key paths with real values, or query results containing personal data into the notebook or the repo. Clear outputs before committing (`jupyter nbconvert --clear-output --inplace <file>`).
- Email is hashed at the source. A raw-email comparison will not match and should be excluded.
