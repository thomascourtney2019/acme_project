#!/usr/bin/env python3
"""Build notebooks/dbt_demo_walkthrough.ipynb (standard library only).

Run from the repo root:  python .claude/skills/dbt-demo-notebook/scripts/build_demo_notebook.py
Edit the cells below, then rebuild. The notebook is the artifact, this file is the source.
"""
import json, pathlib, textwrap, sys

cells = []
def md(t): cells.append({"cell_type": "markdown", "metadata": {}, "source": textwrap.dedent(t).strip("\n").splitlines(True)})
def code(t): cells.append({"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [], "source": textwrap.dedent(t).strip("\n").splitlines(True)})

md("""
# Acme Co. dbt walkthrough

A guided run of the dbt commands for this project. Run the cells top to bottom. Before every command, the text above it explains **what the command does**, **what changes (or does not change) in Snowflake**, and **what you should see**.

Cells that edit a model change it, run dbt, and **always restore the file**, so the repo is left clean.

| Section | What it shows |
|---|---|
| 1 Setup | The environment: dbt version and the Snowflake connection |
| 2 Parse and inspect | The project graph: one shared foundation feeding Marketing and Finance |
| 3 Build | One command that builds and tests everything (12 models, 62 tests) |
| 4 Contract | A breaking change is stopped before it reaches anything downstream |
| 5 Slim CI | Only the changed model and what depends on it |
| 6 Freshness | Only the branches with new data |
| 7 Metrics | One definition of revenue and CAC (`dbt sl` on the platform, or `mf` self-hosted) |
| 8 Verify | The numbers in Snowflake match the baseline |
| 9 Incremental | Only changed rows are read and written, gated by Fivetran sync time |
| 10 Mesh | A second project builds on the shared models |

**Before you start:** `~/.dbt/profiles.yml` points at `FIVETRAN` with role `DBT_DEV_ROLE`, Fivetran has synced, and you opened this notebook from the repo root or the `notebooks/` folder.

**Reading the output.** `[exit 0]` means the command succeeded. `[exit 1]` means it failed. One failure is expected, in section 4.
""")

md("""
## 1. Setup

The next cell defines three helpers used by every later cell. It runs nothing against Snowflake.

- `sh("...")` runs a shell command from the repo root, prints its output as it arrives, and prints `[exit N]` at the end.
- `temporary_edit(path, change)` changes a file for the duration of a `with` block and **always restores the original**, even if the command inside fails.
- `REPO` is the repo root. The cell stops with a clear message if the notebook was not opened inside the project.
""")
code("""
import subprocess, pathlib, re, sys, os, time

REPO = pathlib.Path.cwd()
if not (REPO / "dbt_project.yml").exists():
    REPO = REPO.parent
assert (REPO / "dbt_project.yml").exists(), "Open the notebook from the repo root or notebooks/ folder"

def sh(cmd, quiet=False):
    \"\"\"Run a shell command in the repo and stream its output. Returns the exit code.\"\"\"
    print(f"$ {cmd}")
    p = subprocess.Popen(cmd, shell=True, cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                         env={**os.environ, "NO_COLOR": "1"})
    for line in p.stdout:
        if not quiet:
            print(line, end="")
    p.wait()
    print(f"[exit {p.returncode}]")
    return p.returncode

class temporary_edit:
    \"\"\"Edit a file for the demo and always put it back, even if dbt fails.\"\"\"
    def __init__(self, path, transform):
        self.path, self.transform = REPO / path, transform
    def __enter__(self):
        self.original = self.path.read_text()
        new = self.transform(self.original)
        assert new != self.original, f"Edit did not change {self.path.name}. Check the pattern."
        self.path.write_text(new)
        print(f"edited {self.path.relative_to(REPO)} (will be restored)")
    def __exit__(self, *exc):
        self.path.write_text(self.original)
        print(f"restored {self.path.relative_to(REPO)}")

print("repo:", REPO)
""")

md("""
### `dbt --version` and `dbt debug`

**`dbt --version`** prints the installed dbt engine. This project runs on **dbt 2.0.19 (the Fusion engine)**, the same version Fivetran Transformations runs, so a result here predicts the scheduled job.

**`dbt debug`** checks that dbt can work at all. It:
1. loads `~/.dbt/profiles.yml` and the profile named in `dbt_project.yml` (`starter_project`, target `dev`);
2. checks that `git` is available;
3. opens a connection to Snowflake with the profile's key-pair credentials and runs a trivial test.

It prints the account, user, database, warehouse, schema and role it will use. It **does not build or change anything**.

**Expect:** `All checks passed!`, connection test `OK` in a few seconds, user `DBT_DEV`, role `DBT_DEV_ROLE`, schema `DBT_TC_DEV`. If it fails, see the troubleshooting table at the bottom.
""")
code("""
sh("dbt --version")
sh("dbt debug")
""")

md("""
## 2. Parse and inspect

These commands read the project and describe it. None of them create or change anything in Snowflake (apart from `dbt deps`, which downloads packages to your machine).
""")
md("""
### `dbt deps`

Installs the packages listed in `packages.yml` into the local `dbt_packages/` folder. This project uses `dbt_utils` (for helpers such as `generate_surrogate_key`). It reads the exact versions from `package-lock.yml`, so everyone gets the same ones. It does not touch Snowflake.

**Expect:** `Installed dbt-labs/dbt_utils` and `Finished 'deps' successfully`.

### `dbt parse`

Reads every model, YAML file, macro and test and builds the **project graph** (the manifest) without running any SQL. It is the fastest check that the project is valid: it catches bad `ref()` or `source()` calls, invalid configuration, contract definitions that do not match, and duplicate keys.

**Expect:** exit 0 with one warning, `SemanticModelDeprecated`. The warning is cosmetic: the project's metrics use the older semantic-layer YAML format, which still works. It appears on every command.
""")
code("""
sh("dbt deps")
sh("dbt parse")
""")
md("""
### `dbt ls --select +mart_finance_revenue`

`dbt ls` **lists** resources in the project; it does not run them. `--select` chooses which ones, and the `+` in front of a name means "this resource and everything **upstream** of it".

This asks: what feeds the finance revenue mart? **Expect:** the mart itself, the two shared models (`dim_customers`, `fct_subscriptions`), the staging models (`stg_neon__customers`, `__invoices` and so on), the raw sources, and the tests attached to them. This is the lineage: raw tables, then staging, then shared, then the mart.
""")
code("""
# Lineage as a list: everything that feeds the finance revenue mart
sh("dbt ls --select +mart_finance_revenue")
""")
md("""
### `dbt ls --select group:core_data`

Selects by **group**. Models are assigned to groups in `dbt_project.yml`: the shared layer is `core_data` (access `public`, so other teams may use it), the marketing marts are in group `marketing` and the finance marts in `finance` (access `protected`, so only their own group builds on them).

**Expect:** `dim_customers` v1, `fct_subscriptions` v1 and the tests on them. This is the layer both teams share.

### `dbt ls --select models/marts/marketing models/marts/finance`

Selects by **folder path**. Two paths separated by a space mean "either". **Expect:** the marketing and finance mart models and their tests. Comparing this list with the previous one shows that both teams' marts sit on top of the same two shared models.
""")
code("""
# The shared layer and who is allowed to use it
sh("dbt ls --select group:core_data")
sh("dbt ls --select models/marts/marketing models/marts/finance")
""")

md("""
## 3. Build
""")
md("""
### `dbt source freshness`

Checks how recent the raw data is. For each source table in `models/staging/sources.yml`, dbt runs a small query for the latest value of `_fivetran_synced` (the timestamp Fivetran sets whenever a row is written) and compares its age with the thresholds: **warn after 24 hours, error after 72 hours**. It only reads, and it saves the results in `target/sources.json` (used again in section 6).

**Expect:** five lines, one per source (`campaigns`, `customers`, `invoices`, `payments`, `subscriptions`), each `Passed` with "last updated ... ago". Note that `_fivetran_synced` only moves when a row changes, so an age of several hours is normal here.
""")
code("""
sh("dbt source freshness")
""")
md("""
### `dbt build`

The main command. It runs **models and tests together, in dependency order**, so each model is tested as soon as it is built, and a failure **stops everything downstream of it**. In this project it:

1. tests the 5 raw source tables (10 tests: `unique` and `not_null` on each key);
2. builds the 5 staging models as views (rename, cast, hash);
3. builds the shared models `dim_customers` and `fct_subscriptions` as tables, **checking each against its contract** (column names and types declared in `shared_schema.yml`);
4. builds the marts: marketing, finance (the revenue mart is **incremental**: it merges only invoices that changed, detected with a row hash) and the time spine for metrics;
5. runs the remaining tests (uniqueness, not-null, and two reconciliation tests such as "revenue reconciles to invoices").

Objects are created in `FIVETRAN.DBT_TC_DEV`, your development schema. The Fivetran job does the same into `FIVETRAN.ACME_PROJECT`.

**Expect:** `Summary: 74 total | 74 success` (12 models plus 62 tests) in roughly 15 seconds, with the one `SemanticModelDeprecated` warning. Any `Failed` or `Skipped` line is worth reading.
""")
code("""
sh("dbt build")
""")
md("""
### `dbt show --select dim_customers --limit 5`

Previews a model's output without opening Snowflake. It runs the model's query, limited to 5 rows, and prints the result as a table.

**Expect:** five customers with `customer_id`, name, company, country, acquisition channel and cost. The `email_hash` column holds a hash, not an address: Fivetran hashed the email before it reached Snowflake.
""")
code("""
# Peek at a result without leaving the notebook
sh("dbt show --select dim_customers --limit 5")
""")

md("""
## 4. A breaking change stops before anyone downstream sees it

`dim_customers` has an **enforced contract** in `models/shared/shared_schema.yml`: every column is listed with its `data_type`, and `customer_id` is declared as `varchar`. Contracts make the shared layer safe to depend on, because a change that would alter what consumers receive cannot be deployed by accident.
""")
md("""
### The edit, then `dbt build --select dim_customers+`

The next cell does two things inside a `with temporary_edit(...)` block:

1. **Changes one line** in `models/shared/dim_customers.sql`: `customers.customer_id::varchar` becomes `customers.customer_id::number(38,0)`. The model now returns a number, but the contract still says text.
2. **Runs `dbt build --select dim_customers+`**. The `+` after the name means "this model and everything **downstream**" (the marts and their tests). dbt compiles the model, and **before it creates or replaces the table** it compares the columns the query returns with the contract.

The comparison fails, so the model is not built and **dbt skips every step that depends on it**. The existing table in Snowflake is untouched, so Marketing and Finance keep seeing the last good data. Afterwards the `with` block restores the original file.

**Expect:** `[exit 1]` (this failure is the point), `Failed model dim_customers`, a table with `CUSTOMER_ID | NUMBER | VARCHAR | data type mismatch`, and about 45 `Skipped` lines for the downstream models and tests.
""")
code("""
def break_contract(sql):
    return sql.replace("customers.customer_id::varchar as customer_id",
                       "customers.customer_id::number(38,0) as customer_id")

with temporary_edit("models/shared/dim_customers.sql", break_contract):
    sh("dbt build --select dim_customers+")
""")
md("""
### `git diff --stat -- models`

Shows which files under `models/` differ from the last commit. **Expect: no output**, which proves the edit above was reverted and the repo is clean.
""")
code("""
# Prove the repo is clean again
sh("git diff --stat -- models")
""")
md("""
**To ship a breaking change for real:** add `v: 2` next to `v: 1` in `models/shared/shared_schema.yml` and set a `deprecation_date` on v1. Both versions exist side by side and each team moves when it is ready.

**A non-breaking change** (the contract still passes): add `date_trunc('month', customers.created_at)::date as signup_month` to the final select of `dim_customers.sql` and a `signup_month` column with `data_type: date` in the YAML, then run `dbt build --select dim_customers+`. Adding a documented column is safe, because existing consumers do not use it yet.
""")

md("""
## 5. Slim CI: only rebuild what changed

In a pull request you do not want to rebuild the whole project. dbt can compare your branch with a saved snapshot of the "production" project and select **only what changed, plus what depends on it**.
""")
md("""
### `dbt compile --target-path prod_artifacts`

Compiles every model to plain SQL and writes dbt's description of the project (`manifest.json` and related files) to the folder `prod_artifacts/` instead of the default `target/`. That folder is the saved snapshot. The `rm -rf prod_artifacts` first makes sure the snapshot is fresh. **Nothing is built in Snowflake** (it only reads table metadata).

**Expect:** `Summary: 74 total | 74 success` and a new `prod_artifacts/` folder.
""")
code("""
sh("rm -rf prod_artifacts && dbt compile --target-path prod_artifacts")
""")
md("""
### Edit, then `dbt ls --select state:modified+ --state ./prod_artifacts`

The next cell adds a harmless comment to `dim_customers.sql` (inside a `temporary_edit`, so it is restored). dbt notices that file's contents differ from the snapshot.

- `--state ./prod_artifacts` tells dbt which snapshot to compare with.
- `state:modified` selects resources that changed since the snapshot; the trailing `+` adds everything downstream.

`dbt ls` only lists, so nothing runs. **Expect:** `dim_customers` v1, the four marts that read it (`mart_arr_retention`, `mart_campaign_performance`, `mart_finance_revenue`, `mart_marketing_attribution`) and their tests, and **not** the staging models or `fct_subscriptions`. In CI you would run `dbt build` with the same selector to build only these.
""")
code("""
def add_comment(sql):
    return sql + "\\n-- demo: harmless change to trigger state:modified\\n"

with temporary_edit("models/shared/dim_customers.sql", add_comment):
    sh("dbt ls --select state:modified+ --state ./prod_artifacts")
""")
md("""
To run it for real in CI: `dbt build --select state:modified+ --defer --state ./prod_artifacts`. `--defer` makes unchanged upstream models read from the production tables instead of rebuilding them, so it needs production tables to exist.
""")

md("""
## 6. Only rebuild what has new data

Fivetran changes `_fivetran_synced` only for rows that changed. dbt can therefore compare two freshness checks and select just the branches whose source has new data.
""")
md("""
### Step 1: save a baseline

`dbt source freshness` (see section 3) records the newest sync time for each source in `target/sources.json`. The `cp` copies that file into `prod_artifacts/` so it is kept as the "before" picture.
""")
code("""
sh("dbt source freshness")
sh("mkdir -p prod_artifacts && cp target/sources.json prod_artifacts/sources.json")
""")
md("""
### Step 2: after a change, `dbt ls --select source_status:fresher+ --state ./prod_artifacts`

Run this **after** you change a row in Neon (`seed/neon_demo_day.sql`, part A) and trigger a sync in Fivetran. The cell runs freshness again, then compares the new `target/sources.json` with the baseline. `source_status:fresher` selects sources whose newest sync time advanced; `+` adds everything downstream.

**Expect, with no change in Neon: an empty list.** That is the correct result, because nothing is fresher. After a change and a sync you should see the staging models, shared models and marts that depend on the table that changed. Build only that branch with `dbt build --select source_status:fresher+ --state ./prod_artifacts`.

The dbt platform's **dbt State** feature does this automatically and explains each decision in its Explain tab. It is a billed feature with a 30-day trial and has not been run on this project yet.
""")
code("""
# After a change in Neon and a Fivetran sync:
sh("dbt source freshness")
sh("dbt ls --select source_status:fresher+ --state ./prod_artifacts")
""")

md("""
## 7. One metric definition

Revenue, CAC, payback and LTV:CAC are defined **once** in `models/marts/semantic_layer/` (`semantic_models.yml` and `metrics.yml`). Anyone, or any AI agent, asks for a metric by name and gets the same answer, instead of writing their own SQL.

There are two ways to run the queries. Use whichever is set up.

| | Option A: dbt platform | Option B: self-hosted MetricFlow |
|---|---|---|
| Command | `dbt sl` | `mf` |
| Runs | Remotely on dbt platform | Locally, against your Snowflake |
| Needs | A dbt platform project on a Starter, Enterprise or Enterprise+ plan, `~/.dbt/dbt_cloud.yml`, and a `dbt-cloud: project-id:` block in `dbt_project.yml` | `./setup.sh --with-metricflow` (a separate `.venv-mf`) |

In the first rehearsal Option A failed with `Missing project in dbt_cloud.yaml`, because no dbt platform project was connected. Option B has no platform dependency.

Expected numbers (synthetic seed): recognized revenue 498,100, net revenue 488,500, active ARR 646,800, CAC 3,660, payback 5.19 months, LTV:CAC 1.67.
""")
md("""
### Preparing the metrics tools (next cell)

The cell checks which option is available and defines three helpers:

- **`install_mf()`** creates a separate virtual environment, `.venv-mf`, with dbt Core 1.11 and MetricFlow, using the Python running this notebook. It runs **once**, only if Option A is not configured and `.venv-mf` does not exist, and takes about 2 to 5 minutes. It is kept apart from dbt 2.0 so there are never two `dbt` commands on the same PATH.
- **`prepare_mf()`** runs `dbt parse` with dbt Core to write `target/semantic_manifest.json`, the file `mf` reads. It writes into `target_mf/` and copies only that one file into `target/`, so dbt 2.0's own `manifest.json` is not touched.
- **`metrics("...")`** runs the command with `dbt sl` (Option A) or with `mf` (Option B, which also maps `validate` to `validate-configs`).
""")
code("""
# Which option is available on this machine?
cloud_yml = pathlib.Path.home() / ".dbt" / "dbt_cloud.yml"
has_platform = cloud_yml.exists() and "dbt-cloud" in (REPO / "dbt_project.yml").read_text()
MF = REPO / ".venv-mf" / "bin" / "mf"
print("Option A (dbt sl, dbt platform):", "ready" if has_platform else "not configured")
print("Option B (mf, self-hosted):     ", "ready" if MF.exists() else "not installed. Run ./setup.sh --with-metricflow")

def install_mf():
    \"\"\"One-time install of MetricFlow into its own .venv-mf, using the Python running this notebook.\"\"\"
    venv = REPO / ".venv-mf"
    if not MF.exists():
        assert sh(f'"{sys.executable}" -m venv "{venv}"') == 0
        assert sh(f'"{venv}/bin/python" -m pip install --quiet --upgrade pip') == 0
        assert sh(f'"{venv}/bin/python" -m pip install --quiet --prefer-binary -r requirements-metricflow.txt') == 0
    assert MF.exists(), "MetricFlow did not install. Check the output above."

if not has_platform and not MF.exists():
    print("Installing MetricFlow into .venv-mf. One time only, takes a few minutes...")
    install_mf()
print("Ready:", "dbt platform (dbt sl)" if has_platform else f"self-hosted ({MF})")

def prepare_mf():
    \"\"\"mf reads target/semantic_manifest.json. Build it with dbt Core into target_mf, so dbt 2.0's own manifest is untouched.\"\"\"
    core_dbt = REPO / ".venv-mf" / "bin" / "dbt"
    assert sh(f'"{core_dbt}" parse --target-path target_mf', quiet=True) == 0, "dbt Core parse failed. Run it without quiet to see why."
    assert sh("mkdir -p target && cp target_mf/semantic_manifest.json target/semantic_manifest.json") == 0

def metrics(args):
    \"\"\"Run a MetricFlow command with Option A if configured, otherwise Option B.\"\"\"
    if has_platform:
        return sh("dbt sl " + args)
    assert MF.exists(), "Neither option is set up. Run ./setup.sh --with-metricflow"
    prepare_mf()
    if args.startswith("validate"):
        args = args.replace("validate", "validate-configs", 1)
    return sh(f"{MF} {args}")
""")
md("""
### `validate` (`dbt sl validate` or `mf validate-configs`)

Checks the semantic layer in two stages. First it checks the definitions: every semantic model has valid entities, dimensions and measures, and every metric refers to measures that exist. Then it **runs small queries against Snowflake** to confirm that each dimension, entity, measure and metric can actually be computed from the built tables. It does not change any data. Build the models first (section 3), because the checks read them.

**Expect:** a sequence of green checks ending with `ERRORS: 0`.
""")
code("""
metrics("validate")
""")
md("""
### `query --metrics ...` (all six metrics)

Asks for six metrics by name, with no grouping, so each returns one total. MetricFlow turns the metric definitions into SQL against the built tables, runs it on Snowflake and prints the result as a table. You did not write any SQL, and anyone asking for `net_revenue` gets this same definition.

**Expect:** one row: `total_recognized_revenue` 498,100, `net_revenue` 488,500, `active_arr` 646,800, `customer_acquisition_cost` 3,660, `cac_payback_months` about 5.19, `ltv_to_cac_ratio` about 1.67.
""")
code("""
metrics("query --metrics total_recognized_revenue,net_revenue,active_arr,customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio")
""")
md("""
### `query ... --group-by customer__acquisition_channel`

The same kind of query, split by a **dimension**. `customer__acquisition_channel` means "the `acquisition_channel` attribute of the `customer` entity"; MetricFlow works out the join between the metric's source table and the customer table.

**Expect (CAC, LTV:CAC):** content 900 and 5.26, partner 1,200 and 4.19, paid_search 3,600 and 2.11, paid_social 5,400 and 1.29, events 7,200 and 0.87. Organic customers have no acquisition cost, so they show no CAC. Events has not yet earned back its spend (LTV:CAC below 1); content has, five times over. The figures are synthetic.
""")
code("""
metrics("query --metrics customer_acquisition_cost,ltv_to_cac_ratio --group-by customer__acquisition_channel")
""")

md("""
## 8. Verify the numbers in Snowflake

The checks above show dbt's view of the data. These queries look at the tables directly, as a second opinion. Run them in Snowsight, or use the optional cell below. Use the schema `DBT_TC_DEV` for builds from this notebook or `ACME_PROJECT` for the Fivetran job.

```sql
-- Finance mart: total recognized revenue, total refunds, number of invoices
select sum(recognized_revenue) as recognized_revenue, sum(refund_amount) as refunds, count(*) as invoices
from FIVETRAN.ACME_PROJECT.MART_FINANCE_REVENUE;

-- Fivetran soft deletes: rows deleted in Neon are flagged, not removed
select payment_id, _fivetran_deleted, _fivetran_synced
from FIVETRAN.POSTGRES_STAGING.PAYMENTS where _fivetran_deleted;
```

**Expect:** recognized revenue **498,100**, refunds **9,600**, **521** invoices. The second query returns no rows until you delete a payment in Neon and sync. Baseline from the synthetic seed: active ARR 646,800 across 60 customers, blended CAC 3,660, LTV:CAC 1.67. If a column name differs, check it with `describe table`.
""")
code("""
# Optional: run a query from the notebook. Needs: pip install snowflake-connector-python[pandas] cryptography
# Set SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PRIVATE_KEY_PATH, SNOWFLAKE_ROLE, SNOWFLAKE_WAREHOUSE first.
def q(sql):
    import snowflake.connector
    from cryptography.hazmat.primitives import serialization
    with open(os.path.expanduser(os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"]), "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password=None)
    der = key.private_bytes(serialization.Encoding.DER, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    conn = snowflake.connector.connect(account=os.environ["SNOWFLAKE_ACCOUNT"], user=os.environ["SNOWFLAKE_USER"], private_key=der,
                                       role=os.environ.get("SNOWFLAKE_ROLE"), warehouse=os.environ.get("SNOWFLAKE_WAREHOUSE"))
    try:
        cur = conn.cursor(); cur.execute(sql); return cur.fetch_pandas_all()
    finally:
        conn.close()

# q("select count(*) from FIVETRAN.POSTGRES_STAGING.CUSTOMERS")
""")

md("""
## 9. Incremental loads and freshness

Only two models are incremental, because only they read data that changes row by row: `fct_subscriptions` (a subscription changes plan and status in place) and `mart_finance_revenue` (an invoice gets late payments, refunds and a new owner). Everything else is small and rebuilt each run, or is a view over Fivetran's own incremental load.

**How a run decides what to load.** Fivetran stamps every row it writes with `_fivetran_synced`. Each incremental model keeps the newest stamp it has processed (its *watermark*) and, on the next run, reads only rows stamped later, minus a six-hour safety window (`incremental_lookback_hours`). Nothing new in Neon means nothing is read or written. The revenue mart watches every table an invoice depends on (invoice, payments, subscription, customer, campaign), and it reads the raw tables, so deletes count as changes.

**Try it.** In the Neon SQL editor run **one part** of `seed/neon_incremental_batch.sql` (for example part A, new business), sync the `postgres` connection in Fivetran, then run the cells below. Each part says how many rows to expect.
""")
md("""
### `dbt source freshness`

Before building, check the data arrived. For each source table dbt reads the newest `_fivetran_synced` and compares its age with **that table's own limits** in `models/staging/sources.yml`: transactional tables (`invoices`, `payments`) warn after 12 hours, slow-changing ones (`customers`, `campaigns`) after 48 and 168. It only reads, and it saves `target/sources.json`.

**Expect:** five lines. A table that has not changed in a while can warn even when the pipeline is healthy, because `_fivetran_synced` only moves when a row changes.
""")
code("""
sh("dbt source freshness")
""")
md("""
### `dbt build --select mart_finance_revenue fct_subscriptions`

Builds the two incremental models and their tests. On an incremental run each model's SQL contains a filter like `last_source_synced_at > (newest stored value minus 6 hours)`, so it selects only changed rows, then **merges** them into the existing table on the key (`invoice_id`, `subscription_id`). A row is written only if its content hash or its sync time differs from the stored row. A final `delete` removes rows Fivetran has marked deleted.

The tests are part of the design: `assert_payments_reconcile_to_finance_mart` and `assert_revenue_attribution_matches_customers` fail if a late payment or a re-attributed customer is missed, and `dbt_utils.recency` warns if a watermark stops advancing.

**Expect:** the models run as `incremental`, every test passes, and no `recency` warning.
""")
code("""
sh("dbt build --select mart_finance_revenue fct_subscriptions")
""")
md("""
### See which rows were written

Every row carries the sync time it was built from. Grouping by that time shows the batches: most invoices keep the stamp from the original load, and only the rows you changed carry the new one.

**Expect (after Neon part A):** one large group of 521 invoices and a small newer group of 6. After part C (an upgrade) the customer's invoices (about 10) move to the newest stamp, and no others.
""")
code("""
sh("dbt show --inline \\"select last_source_synced_at, count(*) as invoices from {{ ref('mart_finance_revenue') }} group by 1 order by 1 desc\\" --limit 6")
""")
md("""
### Prove the incremental result is correct

An incremental table is only trustworthy if it equals what a full rebuild would produce. `--full-refresh` drops and rebuilds both models from scratch. Run it after the cells above and compare totals: the figures should not move. Schedule the same command weekly as a drift check, and run it once whenever you change the **logic** of an incremental model.

**Expect:** the same row counts and totals as before the rebuild, and every test passing.
""")
code("""
sh("dbt build --full-refresh --select mart_finance_revenue fct_subscriptions")
""")
md("""
### Tuning the safety window

`--vars '{"incremental_lookback_hours": 0}'` removes the six-hour window, so the models read only rows stamped strictly after the stored watermark. It is the sharpest demonstration of "only new data", but the default of six hours is safer in production, because it re-checks recently loaded rows in case a row committed late. Rows re-read inside the window are not rewritten unless they changed.
""")
code("""
sh("dbt build --select mart_finance_revenue fct_subscriptions --vars '{\\"incremental_lookback_hours\\": 0}'")
""")

md("""
## 10. Mesh: a second project that builds on the first

The Finance team can own its own project and still reuse the shared models. The folder `mesh/finance_consumer` is a second dbt project. Read `mesh/README.md` for the three ways to wire projects together and what is enforced in each.
""")
md("""
### `dbt deps` and `dbt build --select +finance_arr_by_channel` (inside `mesh/finance_consumer`)

**`dbt deps`** reads the consumer's `packages.yml`, which lists the producer project (`shared_architecture`) as a local package, and installs it with `dbt_utils`. This is the "hybrid mesh" route: it works on dbt Core, Fusion and dbt platform. On dbt platform Enterprise the same idea becomes `dependencies.yml` with a `projects:` list and true cross-project `ref`.

**`dbt build --select +finance_arr_by_channel`** builds the one consumer model plus everything upstream of it. The consumer model reads only the producer's **public, contracted, versioned** models, with `ref('shared_architecture', 'dim_customers', v=1)`. The consumer's own contract is also checked, so a wrong column type fails here.

The first run also builds the producer's models into your dev schema, because `+` includes upstream. After that, `--select finance_arr_by_channel` builds only the consumer. In production the producer has its own job.

**Expect:** a pass for every step (about 30), with `finance_arr_by_channel` as the last model. This was tested on dbt Core 1.11 with DuckDB. It has **not** yet been run with dbt 2.0 on Snowflake, so treat the first run as a rehearsal.
""")
code("""
sh("cd mesh/finance_consumer && dbt deps && dbt build --select +finance_arr_by_channel")
""")
md("""
### `dbt show` on the consumer model

Previews the Finance data product: one row per acquisition channel with customer count and active ARR. **Expect:** six channels, and the total of `active_arr` equal to **646,800**, the same figure as `mart_arr_retention` and the `active_arr` metric in section 7. The Finance project reached the same number without re-implementing any customer or subscription logic.
""")
code("""
sh("cd mesh/finance_consumer && dbt show --inline \\"select sum(active_arr) as total_arr, count(*) as channels from {{ ref('finance_arr_by_channel') }}\\"")
""")

md("""
## 11. Leave it clean

### `git status --short -- models`

Lists any file under `models/` that differs from the last commit. **Expect: no output.** The edits in sections 4 and 5 were restored automatically; this is the final proof. If a file is listed, restore it with `git checkout -- <file>`.
""")
code("""
sh("git status --short -- models")
""")

md("""
## Troubleshooting (things that happened while building this)

| Symptom | Cause | Fix |
|---|---|---|
| `dbt1005 Cannot create latest version pointer` | A versioned model with `alias` collides with the auto "latest" view | Keep `latest_version_pointer: {enabled: false}` in `shared_schema.yml` |
| `dbt1059 DuplicateConfigKey` | `profile:` appears twice in `dbt_project.yml` | Remove the duplicate |
| `390100 Incorrect username or password` | Google-SSO users have no password | Use the key-pair service user `DBT_DEV` |
| `390144 JWT token is invalid` | A lowercase user name in the key-pair issuer | Use the upper-case service user `DBT_DEV` |
| `Object ... STG_NEON__... does not exist` | You built one model without its upstream | Run `dbt build`, or `--select +dim_customers+` |
| `Missing project in dbt_cloud.yaml` | `dbt sl` needs a dbt platform project | Use `mf` (the notebook does this automatically) |
| `Unable to load the semantic manifest` | `mf` needs `target/semantic_manifest.json` | `prepare_mf()` builds it; run the section 7 setup cell first |
| Fivetran job fails with no message | Fusion errors are hidden in the Fivetran log | Reproduce locally with the same dbt version. `--debug` is accepted, `--log-level` is not |
| Fivetran runs old code after a push | Git sync lag | Check line numbers in the log, or wait for the sync |
| Source tests fail right after a config change | Hashing triggers a re-sync, so rows are temporarily empty | Wait for the sync to finish and rerun |
""")

nb = {"cells": cells, "metadata": {"kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"}, "language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}
out = pathlib.Path("notebooks/dbt_demo_walkthrough.ipynb")
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps(nb, indent=1))
print(f"wrote {out} ({len(cells)} cells)")
