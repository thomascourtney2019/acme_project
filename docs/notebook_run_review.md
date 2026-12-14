# Demo notebook run review (Dec 14, 2026, dbt 2.0.19 on macOS x86_64)

Run of `notebooks/dbt_demo_walkthrough.ipynb` against Snowflake (`FIVETRAN`, role `DBT_DEV_ROLE`, schema `DBT_TC_DEV`).

## Result by section

| Section | Result | Notes |
|---|---|---|
| 1 Setup (`dbt --version`, `dbt debug`) | Pass | dbt 2.0.19, connection OK in 2.4 s |
| 2 Parse and inspect (`deps`, `parse`, `ls`) | Pass | One warning, `SemanticModelDeprecated` (see below) |
| 3 Build (`source freshness`, `build`, `show`) | Pass | 74 of 74 steps: 12 models, 62 tests, 14.7 s. All 5 sources fresh |
| 4 Contract failure | **Failed, as designed** | See finding 1 |
| 5 Slim CI | Pass | `state:modified+` listed `dim_customers`, its 4 downstream marts and their tests |
| 6 Freshness | Pass, empty list | See finding 3 |
| 7 Metrics (`dbt sl ...`) | **Failed** | See finding 2 |
| 8 and 9 Verify, clean | Pass | `git diff` clean after each edit, so the automatic restore works |

## Finding 1: the contract failure is the demo working
`dbt build --select dim_customers+` returned `exit 1`: `dim_customers` failed and the other 45 steps (downstream marts and tests) were skipped. The error names the column and the reason: `CUSTOMER_ID`, `NUMBER` against the contract's `VARCHAR`, "data type mismatch". The edit was restored and `git diff` was empty afterwards.
Nothing to fix. A red cell with `[exit 1]` is the expected result here. Say so before you run it.

## Finding 2: `dbt sl` fails with `Missing project in dbt_cloud.yaml` (dbt1001)
All three metric cells failed the same way.
**Cause.** Under dbt 2.0 the `dbt sl` prefix runs MetricFlow remotely on dbt platform. It needs a connected platform project: a `~/.dbt/dbt_cloud.yml` downloaded from the platform and a `dbt-cloud: project-id:` block in `dbt_project.yml`. Neither exists, because this project is not connected to dbt platform. It is not a problem with the metric definitions.
**Fix (either option):**
- **A. dbt platform.** Create a project on an account with the Semantic Layer (Starter, Enterprise or Enterprise+), download `dbt_cloud.yml` into `~/.dbt/`, and add the `dbt-cloud` block with the project ID. Never commit `dbt_cloud.yml` (it holds a token).
- **B. Self-hosted MetricFlow with `mf`.** Run `./setup.sh --with-metricflow`. It creates `.venv-mf` with dbt Core 1.11 and `dbt-metricflow`, kept apart from dbt 2.0 so the two never share a PATH. The notebook's section 7 now uses `dbt sl` if the platform is configured and `mf` otherwise.
**Evidence for B.** On a DuckDB stand-in of this project, `mf validate-configs` passed with 0 errors, and `mf query` returned recognized revenue 498,100, net revenue 488,500, active ARR 646,800, CAC 3,660, payback 5.19 months and LTV:CAC 1.67, plus the five channel rows (events 0.87, content 5.26). These match the Snowflake baseline. This has not yet been run against your Snowflake.

## Finding 3: `source_status:fresher+` returned nothing
Expected. Nothing changed in Neon between the two freshness checks, so no source is fresher than the saved baseline. To show it working: change a row in Neon (`seed/neon_demo_day.sql`, part A), sync in Fivetran, then rerun the second cell of section 6.

## Finding 4: the `SemanticModelDeprecated` warning on every command
Cosmetic. dbt 2.0 prefers the new semantic-layer YAML, and this project uses the legacy spec. Do not migrate before the demo: the `mf` fallback runs on dbt Core 1.11, which reads the legacy spec. Say it if asked: migration is one `dbt-autofix` command.

## Other changes made after this review
- Notebook commands now run with `NO_COLOR=1`, so saved outputs no longer contain terminal color codes.
- `setup.sh` installs with `--prefer-binary` (fixes the `cryptography` build failure on Intel Macs).

## Round 2 (same day): `AssertionError: Neither option is set up`
**Symptom.** Section 7 stopped at `metrics("validate")` because `.venv-mf` did not exist. The notebook was working as written: it expected you to run `./setup.sh --with-metricflow` first.
**Fixes.**
1. The notebook now installs `.venv-mf` itself the first time (one cell, 2 to 5 minutes), using the Python running the notebook.
2. Found while testing, before it could fail on your machine: `mf` also needs `target/semantic_manifest.json`, and dbt 2.0 does not write it. The notebook now runs `dbt parse` with dbt Core from `.venv-mf` into `target_mf/` and copies only that one file into `target/`, so dbt 2.0's own `manifest.json` is untouched.
3. Intel Macs have no prebuilt `cryptography` wheel newer than 48, and `pyOpenSSL` 26 asks for 49 or newer, which would send pip back to compiling with Rust (the first setup failure). Both requirements files now cap `cryptography` below 49.
**Tested (not on Snowflake).** On a DuckDB copy of this project the notebook's own section 7 cells ran end to end: install into a fresh venv, `dbt parse`, `mf validate-configs` (0 errors), and both `mf query` cells, with the baseline numbers (498,100 revenue, 646,800 ARR, 3,660 CAC, 1.67 LTV:CAC). Binary wheels for your platform (macOS x86_64, Python 3.12) were checked with `pip download`.
**Still untested.** The same cells against your Snowflake, from your Mac.
