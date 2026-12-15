# Demo playbook: mapping the challenge phases to this repo

## Run of show (60 min, discovery already happened)
| Min | Segment | What happens | Assets |
|---|---|---|---|
| 0-3 | Open and recap | Agenda, recap of discovery, ask for corrections | agenda, discovery, heard slides |
| 3-10 | Why it matters | Answer first, Marketing's result, validation elsewhere | exec, act1-marketing, proof |
| 10-42 | Live in the product | 3 or 4 modules, interruptions welcome | architecture, demo-map, notebook |
| 42-52 | ROI, risk and questions | Impact, ROI, alternatives, security, adoption | impact, roi, obj-platform, obj-security, risk |
| 52-60 | Next step and feedback | Pilot, CTA, then out of role: three asks | poc, cta, asks |

If the panel interrupts early, answer briefly and say where it is covered. If time runs short, cut a module, never the next step.

## Pre-work
- Rehearse the recap so it takes two minutes. The specifics are invented; keep them consistent across slides and speech.
- Dry run the full notebook once on Dec 21. Have `seed/neon_incremental_batch.sql` ready.

## Modules (pick by pain)
| Module | Time | Command path | Proof point |
|---|---|---|---|
| A. Ingest and freshness | 4 min | Fivetran sync, `dbt source freshness` | Per-table thresholds |
| B. Incremental, change in -> changed rows out | 6 min | Run `neon_incremental_batch.sql`, sync, `dbt build` | Few rows rewritten, not whole table |
| C. Schema change self-heals | 5 min | `neon_schema_change.sql`, sync, `dbt build` | `append_new_columns`, contracts |
| D. Trust: contracts, tests, lineage | 5 min | `dbt build`, docs / Catalog | Contract failure blocks bad change |
| E. One metric, many consumers | 5 min | Semantic layer / `mf` | CAC, LTV:CAC by channel |
| F. Mesh: Finance consumes Marketing | 5 min | `mesh/finance_consumer` | `ref('shared_architecture', ...)` |

Total 30 min; pick 3 to 4 live and show the others as slides.

## dbt platform note
The brief says "dbt Cloud"; the product is now called dbt platform. Studio IDE, Catalog, CI jobs and the Semantic Layer are there. This repo has no dbt platform project yet: decide before Dec 22 whether to create a trial (your call), otherwise demo with local dbt, the notebook and Fivetran Transformations, and say plainly what runs where.

## Branching
- They say "we are on Snowflake already": lead with objections slide vs Snowflake-native.
- They say "Databricks": see OBJECTIONS.md.
- They stall or go quiet: ask "which of those three hurts most this quarter?" and pick one module.

## Fallbacks
- Fivetran sync slow: show the last completed sync and `_fivetran_synced`.
- Snowflake or network down: show `docs/incremental_test_results.md` and slides (test copy numbers, labelled).
- A command fails: say what it means, show the fix path in the runbook. Do not hide it.

## Honesty
Numbers from the DuckDB test copy are labelled as such. Not yet verified on Snowflake, in the Fivetran job, or on dbt 2.0 (Fusion): rehearse before Dec 22.
