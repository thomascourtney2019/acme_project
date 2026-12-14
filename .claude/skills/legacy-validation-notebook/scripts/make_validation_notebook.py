#!/usr/bin/env python3
"""Generate a Jupyter notebook that compares a legacy query to a dbt model.

Standard library only. Example:

  python make_validation_notebook.py \
      --name finance_revenue \
      --legacy-sql legacy/revenue.sql \
      --dbt-relation FIVETRAN.ACME_PROJECT.MART_FINANCE_REVENUE \
      --keys invoice_id \
      --out notebooks/validate_finance_revenue.ipynb
"""
import argparse, json, pathlib, sys, textwrap


def md(text):
    return {"cell_type": "markdown", "metadata": {}, "source": textwrap.dedent(text).strip("\n").splitlines(True)}


def code(text):
    return {"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [],
            "source": textwrap.dedent(text).strip("\n").splitlines(True)}


def build(a):
    legacy_sql = pathlib.Path(a.legacy_sql).read_text().strip().rstrip(";")
    keys = [k.strip().lower() for k in a.keys.split(",") if k.strip()]
    ignore = [c.strip().lower() for c in a.ignore_cols.split(",") if c.strip()]
    cells = []
    cells.append(md(f"""
        # Validate `{a.name}`: legacy query vs dbt model

        This notebook runs the legacy query and the dbt model, then compares them. A result is only trusted when every check in the final summary passes, or each difference is explained and accepted by the owner.

        | | |
        |---|---|
        | Legacy | the query in the **Legacy query** cell |
        | dbt | `{a.dbt_relation}` |
        | Keys | `{", ".join(keys)}` |

        **Credentials.** Set environment variables before you start Jupyter. Never put keys in this notebook.
        `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, `SNOWFLAKE_PRIVATE_KEY_PATH`, `SNOWFLAKE_ROLE`, `SNOWFLAKE_WAREHOUSE`.
        If the legacy system is a different account, also set the same names with a `LEGACY_` prefix (for example `LEGACY_SNOWFLAKE_ACCOUNT`). For a non-Snowflake legacy system, replace `run_legacy` below.
        """))
    cells.append(code("""
        # %pip install snowflake-connector-python pandas cryptography  # uncomment if needed
        import os, pandas as pd
        pd.set_option("display.max_columns", 100, "display.width", 200)
        """))
    cells.append(md("## 1. Parameters"))
    cells.append(code(f"""
        DBT_RELATION = {a.dbt_relation!r}
        KEYS = {keys!r}                 # columns that identify one row
        IGNORE_COLUMNS = {ignore!r}     # columns to leave out (audit columns, load timestamps)
        TOLERANCE = {a.tolerance!r}     # absolute tolerance for numeric differences
        SAMPLE_ROWS = 10
        MAX_ROWS = {a.max_rows!r}        # safety limit for the in-memory comparison
        """))
    cells.append(md("## 2. Legacy query\nPaste or edit the production query here. It runs exactly as written."))
    cells.append(code("LEGACY_SQL = " + repr(legacy_sql) + "\n"))
    cells.append(md("## 3. Connect and load both result sets"))
    cells.append(code("""
        import snowflake.connector
        from cryptography.hazmat.primitives import serialization

        def _env(prefix, name, default=None):
            return os.environ.get(f"{prefix}{name}") or os.environ.get(name) or default

        def connect(prefix=""):
            key_path = _env(prefix, "SNOWFLAKE_PRIVATE_KEY_PATH")
            with open(os.path.expanduser(key_path), "rb") as f:
                key = serialization.load_pem_private_key(f.read(), password=None)
            der = key.private_bytes(serialization.Encoding.DER, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
            return snowflake.connector.connect(
                account=_env(prefix, "SNOWFLAKE_ACCOUNT"), user=_env(prefix, "SNOWFLAKE_USER"),
                private_key=der, role=_env(prefix, "SNOWFLAKE_ROLE"), warehouse=_env(prefix, "SNOWFLAKE_WAREHOUSE"))

        def run(conn, sql):
            cur = conn.cursor()
            try:
                cur.execute(sql)
                df = cur.fetch_pandas_all()
            finally:
                cur.close()
            df.columns = [c.lower() for c in df.columns]
            return df

        def run_legacy(sql):
            conn = connect("LEGACY_")
            try:
                return run(conn, sql)
            finally:
                conn.close()

        def run_dbt(sql):
            conn = connect("")
            try:
                return run(conn, sql)
            finally:
                conn.close()

        legacy_df = run_legacy(LEGACY_SQL)
        dbt_df = run_dbt(f"select * from {DBT_RELATION}")
        print(f"legacy rows: {len(legacy_df):,}   dbt rows: {len(dbt_df):,}")
        assert max(len(legacy_df), len(dbt_df)) <= MAX_ROWS, "Too many rows for the in-memory check. Use the SQL EXCEPT check below."
        """))
    cells.append(md("## 4. Checks\nEach check records PASS or FAIL in `results`."))
    cells.append(code("""
        results = []
        def record(check, ok, detail=""):
            results.append({"check": check, "result": "PASS" if ok else "FAIL", "detail": detail})
            print(("PASS  " if ok else "FAIL  ") + check + (f"  ({detail})" if detail else ""))

        ignore = set(IGNORE_COLUMNS)
        legacy_cols = [c for c in legacy_df.columns if c not in ignore]
        dbt_cols = [c for c in dbt_df.columns if c not in ignore]
        common = [c for c in legacy_cols if c in dbt_cols]
        only_legacy = sorted(set(legacy_cols) - set(dbt_cols))
        only_dbt = sorted(set(dbt_cols) - set(legacy_cols))
        missing_keys = [k for k in KEYS if k not in common]
        assert not missing_keys, f"Key columns missing from one side: {missing_keys}"

        # 4.1 Schema
        record("Same columns on both sides", not only_legacy and not only_dbt,
               f"only in legacy: {only_legacy}; only in dbt: {only_dbt}" if (only_legacy or only_dbt) else "")

        # 4.2 Row counts
        record("Row counts match", len(legacy_df) == len(dbt_df), f"legacy {len(legacy_df):,} vs dbt {len(dbt_df):,}")

        # 4.3 Key uniqueness and nulls
        for name, df in (("legacy", legacy_df), ("dbt", dbt_df)):
            dupes = int(df.duplicated(subset=KEYS).sum())
            nulls = int(df[KEYS].isna().any(axis=1).sum())
            record(f"Keys unique and not null in {name}", dupes == 0 and nulls == 0, f"{dupes} duplicate, {nulls} null")
        """))
    cells.append(code("""
        # 4.4 Null counts per column
        nulls = pd.DataFrame({"legacy_nulls": legacy_df[common].isna().sum(), "dbt_nulls": dbt_df[common].isna().sum()})
        nulls["diff"] = nulls["dbt_nulls"] - nulls["legacy_nulls"]
        display(nulls[nulls["diff"] != 0] if (nulls["diff"] != 0).any() else nulls.head(0))
        record("Null counts match per column", bool((nulls["diff"] == 0).all()),
               f"{int((nulls['diff'] != 0).sum())} column(s) differ")

        # 4.5 Totals of numeric columns
        num_cols = [c for c in common if pd.api.types.is_numeric_dtype(legacy_df[c]) and pd.api.types.is_numeric_dtype(dbt_df[c]) and c not in KEYS]
        totals = pd.DataFrame({"legacy_sum": legacy_df[num_cols].sum(), "dbt_sum": dbt_df[num_cols].sum()})
        totals["abs_diff"] = (totals["dbt_sum"] - totals["legacy_sum"]).abs()
        display(totals)
        record("Numeric totals match within tolerance", bool((totals["abs_diff"] <= TOLERANCE * max(1, len(legacy_df))).all()),
               f"{int((totals['abs_diff'] > TOLERANCE * max(1, len(legacy_df))).sum())} column(s) differ")
        """))
    cells.append(code("""
        # 4.6 Row-level comparison on the keys
        merged = legacy_df[common].merge(dbt_df[common], on=KEYS, how="outer", suffixes=("_legacy", "_dbt"), indicator=True)
        missing_in_dbt = merged[merged["_merge"] == "left_only"]
        extra_in_dbt = merged[merged["_merge"] == "right_only"]
        both = merged[merged["_merge"] == "both"]
        record("No keys missing from dbt", missing_in_dbt.empty, f"{len(missing_in_dbt):,} missing")
        record("No extra keys in dbt", extra_in_dbt.empty, f"{len(extra_in_dbt):,} extra")

        def differs(col):
            a, b = both[f"{col}_legacy"], both[f"{col}_dbt"]
            if pd.api.types.is_numeric_dtype(a) and pd.api.types.is_numeric_dtype(b):
                return ~((a - b).abs() <= TOLERANCE) & ~(a.isna() & b.isna())
            return ~((a.astype(str) == b.astype(str)) | (a.isna() & b.isna()))

        value_cols = [c for c in common if c not in KEYS]
        mismatch_counts = {c: int(differs(c).sum()) for c in value_cols}
        bad = {c: n for c, n in mismatch_counts.items() if n}
        record("Every column value matches on shared keys", not bad, f"{len(bad)} column(s) differ" if bad else "")
        display(pd.Series(mismatch_counts, name="rows that differ").to_frame())
        """))
    cells.append(code("""
        # 4.7 Samples of what differs
        if len(missing_in_dbt):
            print("Keys in legacy but not in dbt (sample):"); display(missing_in_dbt[KEYS].head(SAMPLE_ROWS))
        if len(extra_in_dbt):
            print("Keys in dbt but not in legacy (sample):"); display(extra_in_dbt[KEYS].head(SAMPLE_ROWS))
        for c in bad:
            print(f"Column {c}: sample of differing rows")
            display(both.loc[differs(c), KEYS + [f"{c}_legacy", f"{c}_dbt"]].head(SAMPLE_ROWS))
        """))
    cells.append(md("""
        ## 5. Optional: warehouse-side check for large tables
        If both sides are in one Snowflake account, compare inside the warehouse and avoid loading rows. Zero rows in both directions means the results are identical.
        """))
    cells.append(code("""
        cols = ", ".join(common)
        except_sql = f\"\"\"
        select 'legacy_not_in_dbt' as direction, count(*) as row_count from (
            select {cols} from ({LEGACY_SQL}) except select {cols} from {DBT_RELATION})
        union all
        select 'dbt_not_in_legacy', count(*) from (
            select {cols} from {DBT_RELATION} except select {cols} from ({LEGACY_SQL}))
        \"\"\"
        print(except_sql)
        # display(run_dbt(except_sql))   # uncomment to run (the legacy query must be reachable from the dbt connection)
        """))
    cells.append(md("## 6. Verdict"))
    cells.append(code("""
        summary = pd.DataFrame(results)
        display(summary)
        failed = summary[summary["result"] == "FAIL"]
        print("\\nOVERALL: " + ("PASS. The dbt model reproduces the legacy result." if failed.empty else f"FAIL. {len(failed)} check(s) need an explanation."))
        """))
    cells.append(md("""
        ## 7. Sign-off
        | Item | Value |
        |---|---|
        | Date run | |
        | Run by | |
        | Differences explained and accepted by | |
        | Legacy query retired on | |
        """))
    return {"cells": cells, "metadata": {"kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
            "language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--name", required=True)
    p.add_argument("--legacy-sql", required=True, help="file holding the legacy SELECT statement")
    p.add_argument("--dbt-relation", required=True, help="DATABASE.SCHEMA.TABLE of the dbt model output")
    p.add_argument("--keys", required=True, help="comma-separated key columns")
    p.add_argument("--ignore-cols", default="", help="comma-separated columns to ignore")
    p.add_argument("--tolerance", type=float, default=0.01)
    p.add_argument("--max-rows", type=int, default=2000000)
    p.add_argument("--out", required=True)
    a = p.parse_args()
    nb = build(a)
    out = pathlib.Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(nb, indent=1))
    print(f"wrote {out} ({len(nb['cells'])} cells)")


if __name__ == "__main__":
    sys.exit(main())
