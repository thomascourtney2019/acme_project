# Demo playbook: mapping the challenge phases to this repo

## Run of show (60 min)
| Min | Phase | What happens | Assets |
|---|---|---|---|
| 0-2 | Open | One-line framing, set the agenda, no product yet | Cover, agenda slides |
| 2-15 | Live discovery (10-15) | Ask, probe, capture. No slides or code | DISCOVERY_GUIDE.md, "What I heard" slide |
| 15-43 | Tailored demo (20-30) | Playback pains, then 3 or 4 modules chosen from what they said | Demo map slide, notebook sections, dbt platform |
| 43-55 | Q&A and objections (10-15) | Answer from OBJECTIONS.md, use appendix slides | Objection slides |
| 55-60 | Close | POC, next step, then out of role: three asks | poc, cta, asks |

If discovery runs long, cut a demo module, never the playback.

## Pre-work (case study prompt)
- Read the prospect profile; write 3 hypotheses (slow pipelines, siloed metrics, broken dashboards). The "What I heard" slide is pre-filled with them. Replace with real answers live.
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
