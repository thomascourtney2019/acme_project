# Contributing

This project defines Acme's shared data models and governed business metrics. Several teams build on it, so changes go through review. This guide is for people and for AI agents.

## Ownership

Every model belongs to a dbt group, and every metric names an owner. Groups are defined in `models/groups.yml`.

| Area | Group / owner | Paths |
|---|---|---|
| Staging models, shared core models, time spine | Core Data | `models/staging/`, `models/shared/`, `models/marts/semantic_layer/time_spine*` |
| Marketing mart | Marketing Analytics | `models/marts/marketing/` |
| Finance mart, metrics, saved query | Finance Analytics | `models/marts/finance/`, `models/marts/semantic_layer/` |

`.github/CODEOWNERS` routes pull requests that touch these paths to the owner. Replace the placeholder handle there with the real team handle when one exists.

## What needs the owner's approval

- Any change to a metric: its filter, expression, aggregation, label or description (`models/marts/finance/finance_schema.yml`, `models/marts/semantic_layer/metrics.yml`).
- Any change to a business rule in SQL, for example `recognized_revenue` in `mart_finance_revenue.sql`.
- Adding, removing or renaming a column on a public model (`dim_customers`, `fct_invoices`). Other teams build on these.
- Changing a model's group or access level.

A pull request that changes any of these should say what changed, why, and what the new numbers are for the demo data.

## Workflow

1. Branch from `main`. Use a short, descriptive name, for example `finance/add-refund-rate`.
2. Make the change. Keep it small and focused.
3. Run the checks in the developer guide (`dbt parse`, then `dbt build` on what you changed and what depends on it).
4. Commit with a message that says what and why, in the present tense: "Add owner to refunds metric".
5. Open a pull request. Include: what changed, which owner should review it, how you tested it, and any change in the expected values.
6. Wait for the owner's review and a passing CI run before merging.

## Pull request checklist

- [ ] `dbt parse` passes.
- [ ] `dbt build` passes for the affected models and everything downstream.
- [ ] Tests exist for the new logic. Nothing was removed or loosened to get a pass.
- [ ] If a metric changed: the owner is tagged, descriptions are updated, and the expected values in `README.md` still match (or the PR explains why they changed).
- [ ] No credentials, tokens or private keys in the diff.
- [ ] If a source or Fivetran setting changed: the PR explains the effect on `_fivetran_deleted`, freshness and tests.

## Rules for AI agents

- Make changes on a branch and propose them as a pull request. Do not push to `main`.
- Say what you ran and what you did not. If you could not run dbt, say so. Do not claim a change works unless you checked it.
- Do not invent expected values. Take them from the repo or from a run.
- Do not edit generated or local files: `target/`, `logs/`, `dbt_packages/`, `build.log`.
- If a rule here conflicts with a request, stop and ask the person which one wins.
