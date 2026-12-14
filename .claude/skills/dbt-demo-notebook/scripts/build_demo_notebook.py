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
# Acme Co. dbt walkthrough for the live demo

Run the cells top to bottom while you talk. Each section says **what to say**, then runs the command.
Cells that edit a model change it, run dbt, and **always restore the file**, so the repo is left clean.

| Section | Outcome for the audience |
|---|---|
| 1 Setup | The environment is the same one Fivetran runs (dbt 2.0.19) |
| 2 Parse and inspect | One project, shared models feed Marketing and Finance |
| 3 Build | 12 models and 62 tests pass in one command |
| 4 Contract | A breaking change is stopped before anyone downstream sees it |
| 5 Slim CI | Only the changed model and its dependents rebuild |
| 6 Freshness | Only rebuild what has new data |
| 7 Metrics | One definition of revenue and CAC (`dbt sl` on the platform, or `mf` self-hosted) |
| 8 Verify | Numbers in Snowflake match the baseline |

**Before you start:** `~/.dbt/profiles.yml` points at `FIVETRAN` with role `DBT_DEV_ROLE`, Fivetran has synced, and you opened this notebook from the repo root or the `notebooks/` folder.
""")

md("## 1. Setup")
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
md("**Say:** this is the same dbt version that Fivetran Transformations runs, so what works here works in the scheduled job.")
code("""
sh("dbt --version")
sh("dbt debug")
""")

md("""
## 2. Parse and inspect

**Say:** one project. `dim_customers` and `fct_subscriptions` are built once and feed both Marketing and Finance.
""")
code("""
sh("dbt deps")
sh("dbt parse")
""")
code("""
# Lineage as a list: everything that feeds the finance revenue mart
sh("dbt ls --select +mart_finance_revenue")
""")
code("""
# The shared layer and who is allowed to use it
sh("dbt ls --select group:core_data")
sh("dbt ls --select models/marts/marketing models/marts/finance")
""")

md("""
## 3. Build

**Say:** one command builds, tests and gates everything. Source tests run first, so bad data stops here.
On Fivetran this same build ran 74 steps (12 models, 62 tests) in about 23 seconds.
""")
code("""
sh("dbt source freshness")
""")
code("""
sh("dbt build")
""")
code("""
# Peek at a result without leaving the notebook
sh("dbt show --select dim_customers --limit 5")
""")

md("""
## 4. A breaking change stops before anyone downstream sees it

**Say:** I will change the type of `customer_id`. The model has an enforced contract, so dbt refuses to replace the table, and the Marketing and Finance marts that depend on it are skipped.

Expected: a contract error naming `customer_id`, then downstream models skipped. The edit is reverted automatically.
""")
code("""
def break_contract(sql):
    return sql.replace("customers.customer_id::varchar as customer_id",
                       "customers.customer_id::number(38,0) as customer_id")

with temporary_edit("models/shared/dim_customers.sql", break_contract):
    sh("dbt build --select dim_customers+")
""")
code("""
# Prove the repo is clean again
sh("git diff --stat -- models")
""")
md("""
**To ship it for real:** add `v: 2` next to `v: 1` in `models/shared/shared_schema.yml` and set a `deprecation_date` on v1. Each team moves when it is ready.

**A safe change** (the contract still passes): add `date_trunc('month', customers.created_at)::date as signup_month` to the final select of `dim_customers.sql` and a `signup_month` column with `data_type: date` in the YAML, then run `dbt build --select dim_customers+`.
""")

md("""
## 5. Slim CI: only rebuild what changed

**Say:** on a pull request, dbt compares to the production state and builds only the changed model and what depends on it.
Step 1 saves the "production" state. Step 2 makes a harmless change and shows what would run.
""")
code("""
sh("rm -rf prod_artifacts && dbt compile --target-path prod_artifacts")
""")
code("""
def add_comment(sql):
    return sql + "\\n-- demo: harmless change to trigger state:modified\\n"

with temporary_edit("models/shared/dim_customers.sql", add_comment):
    sh("dbt ls --select state:modified+ --state ./prod_artifacts")
""")
md("""
Expected: `dim_customers` and the models that depend on it, nothing else.
To run it for real in CI: `dbt build --select state:modified+ --defer --state ./prod_artifacts` (needs production tables to defer to).
""")

md("""
## 6. Only rebuild what has new data

**Say:** Fivetran only advances `_fivetran_synced` when rows change, so dbt can see which sources are fresher and rebuild just those branches.
First run saves a baseline. After you change a row in Neon and sync in Fivetran, run the second cell.
""")
code("""
sh("dbt source freshness")
sh("mkdir -p prod_artifacts && cp target/sources.json prod_artifacts/sources.json")
""")
code("""
# After a change in Neon and a Fivetran sync:
sh("dbt source freshness")
sh("dbt ls --select source_status:fresher+ --state ./prod_artifacts")
""")
md("`dbt build --select source_status:fresher+ --state ./prod_artifacts` builds only that branch. dbt State on the dbt platform does the same automatically and explains each decision in its **Explain** tab (billed feature with a 30-day trial, rehearse first).")

md("""
## 7. One metric definition

**Say:** Finance and Marketing, and any AI agent, query the same definitions instead of each writing their own SQL.

There are two ways to run it. Use whichever is set up before the demo.

| | Option A: dbt platform | Option B: self-hosted MetricFlow |
|---|---|---|
| Command | `dbt sl` | `mf` |
| Runs | Remotely on dbt platform | Locally, against your Snowflake |
| Needs | A dbt platform project on a Starter, Enterprise or Enterprise+ plan, `~/.dbt/dbt_cloud.yml`, and a `dbt-cloud: project-id:` block in `dbt_project.yml` | `./setup.sh --with-metricflow` (a separate `.venv-mf`) |

In the first rehearsal Option A failed with `Missing project in dbt_cloud.yaml`, because no dbt platform project was connected. Option B has no platform dependency, and **the next cell installs it automatically** the first time (about 2 to 5 minutes).
Expected numbers (synthetic seed): recognized revenue 498,100, net revenue 488,500, active ARR 646,800, CAC 3,660, payback 5.19 months, LTV:CAC 1.67.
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
code("""
metrics("validate")
""")
code("""
metrics("query --metrics total_recognized_revenue,net_revenue,active_arr,customer_acquisition_cost,cac_payback_months,ltv_to_cac_ratio")
""")
code("""
metrics("query --metrics customer_acquisition_cost,ltv_to_cac_ratio --group-by customer__acquisition_channel")
""")
md("Expected by channel (CAC, LTV:CAC): content 900 and 5.26, partner 1,200 and 4.19, paid_search 3,600 and 2.11, paid_social 5,400 and 1.29, events 7,200 and 0.87. Organic has no CAC.")

md("""
## 8. Verify the numbers in Snowflake

Baseline from the synthetic seed: recognized revenue **498,100**, refunds **9,600**, 521 invoices, active ARR **646,800** across 60 customers, blended CAC **3,660**, LTV:CAC **1.67**.
Run these in Snowsight, or use the optional cell below. Replace the schema with `DBT_TC_DEV` for local builds or `ACME_PROJECT` for the Fivetran job.

```sql
select sum(recognized_revenue) as recognized_revenue, sum(refund_amount) as refunds, count(*) as invoices
from FIVETRAN.ACME_PROJECT.MART_FINANCE_REVENUE;

select payment_id, _fivetran_deleted, _fivetran_synced
from FIVETRAN.POSTGRES_STAGING.PAYMENTS where _fivetran_deleted;
```
(If a column name differs, check it with `describe table`.)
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
## 9. Leave it clean
""")
code("""
sh("git status --short -- models")
""")

md("""
## Troubleshooting (things that happened while building this demo)

| Symptom | Cause | Fix |
|---|---|---|
| `dbt1005 Cannot create latest version pointer` | A versioned model with `alias` collides with the auto "latest" view | Keep `latest_version_pointer: {enabled: false}` in `shared_schema.yml` |
| `dbt1059 DuplicateConfigKey` | `profile:` appears twice in `dbt_project.yml` | Remove the duplicate |
| `390100 Incorrect username or password` | Google-SSO users have no password | Use the key-pair service user `DBT_DEV` |
| `390144 JWT token is invalid` | A lowercase user name in the key-pair issuer | Use the upper-case service user `DBT_DEV` |
| `Object ... STG_NEON__... does not exist` | You built one model without its upstream | Run `dbt build`, or `--select +dim_customers+` |
| Fivetran job fails with no message | Fusion errors are hidden in the Fivetran log | Reproduce locally with the same dbt version. `--debug` is accepted, `--log-level` is not |
| Fivetran runs old code after a push | Git sync lag | Check line numbers in the log, or wait for the sync |
| Source tests fail right after a config change | Hashing triggers a re-sync, so rows are temporarily empty | Wait for the sync to finish and rerun |
""")

nb = {"cells": cells, "metadata": {"kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"}, "language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}
out = pathlib.Path("notebooks/dbt_demo_walkthrough.ipynb")
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps(nb, indent=1))
print(f"wrote {out} ({len(cells)} cells)")
