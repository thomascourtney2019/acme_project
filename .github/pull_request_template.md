<!--
Thanks for opening a pull request. Fill in each section. Delete the
"Path" sections that don't apply to your change, and tick boxes as you
complete them. Reviewers won't approve until every box in the sections
you keep is ticked or explained.
-->

## What changed and why

<!-- One or two sentences. Who asked for it, and what business question it answers. -->

**Requested by:**
**Ticket / thread:**

## Type of change

Tick everything that applies. Each one adds a section below.

- [ ] **Metric definition**: a metric's filter, expression, aggregation, label or description (`models/marts/finance/finance_schema.yml`, `models/marts/semantic_layer/metrics.yml`) → Path A
- [ ] **New metric or saved query** → Path A
- [ ] **Business rule in SQL**, for example `recognized_revenue` in `mart_finance_revenue.sql` → Path B
- [ ] **Shared core model** (`dim_customers`, `fct_invoices`): logic, or a column added, removed or renamed → Path C
- [ ] **Staging, source or Fivetran setting** → Path D
- [ ] **Ownership or access**: `groups.yml`, a model's `access` level, or `CODEOWNERS` → Path E
- [ ] **Marketing mart only**
- [ ] **Tests or documentation only**

## Who needs to approve

GitHub requests these reviewers automatically from `CODEOWNERS`. One approval from each row that applies is required before merging.

| If you changed… | Approval from | Why |
|---|---|---|
| A metric or saved query | Chris or Hayley (engineering), **plus** the Finance metric owner's written sign-off in this thread | Finance owns what the number means; engineering owns the code |
| Finance mart SQL | Chris or Hayley, **plus** Finance sign-off if a business rule changed | The rule decides every Finance number |
| Shared core models | Chris or Hayley, Neal, **and** Marketing Analytics | Finance and Marketing both build on these |
| Tests | Chris or Hayley, and Marketing Analytics | A test can't be weakened without both teams seeing it |
| Staging, `dbt_project.yml`, `packages.yml` | Core Data | How raw Fivetran data is cleaned and loaded |
| Marketing mart | Marketing Analytics | Marketing's own logic |
| `groups.yml` or `CODEOWNERS` | Every team, plus the repo owner | Changes who owns what |

- [ ] **Finance metric owner sign-off** (needed for Paths A and B): link the comment where they confirm the new meaning: ____

---

## Path A: Metric definition, new metric or saved query

- [ ] **Change or new metric?** If a team needs a *different* number (for example Treasury's fiscal quarter, or paid-only sales), add a new metric with its own owner instead of changing an existing one.
- [ ] `description` states the definition in plain language and names the owner.
- [ ] `meta.owner` is correct. `meta.certified` is reviewed: a new or changed meaning starts as `certified: false` until Finance confirms it.
- [ ] The MetricFlow SQL in the description is regenerated:
      `dbt sl query --metrics <metric> --group-by metric_time__quarter --compile`
- [ ] Downstream checked in lineage: derived metrics (`net_revenue`, `revenue_per_active_customer`), the `q1_sales` saved query, and Ask Acme.
- [ ] Before and after values recorded in **Expected values** below.
- [ ] People who use this number are told what changes and when: Finance, regional leads, and the Ask Acme owners.

## Path B: Business rule in SQL

- [ ] The unit test for the rule is updated in the same PR (for example `test_recognized_revenue_rule`). Reviewers: check the test was changed to match the new rule, not loosened to get a pass.
- [ ] The model contract still holds, or is changed on purpose and explained here.
- [ ] Reconciliation tests pass: `assert_finance_mart_matches_fct_invoices`, `assert_invoices_reconcile_to_staging`, `assert_payments_reconcile_to_fct_invoices`.
- [ ] Metric descriptions that describe this rule are updated (Path A).

## Path C: Shared core models

- [ ] Both marts (`mart_finance_revenue`, `mart_campaign_performance`) build and pass their tests.
- [ ] Column added, removed or renamed: contracts updated, and downstream models checked in lineage.
- [ ] Marketing Analytics has reviewed, not just Finance.

## Path D: Staging, source or Fivetran setting

- [ ] Staging still filters to live rows (`_fivetran_deleted`), and source tests still check live rows only.
- [ ] Freshness thresholds are still right (warn at 24 hours, error at 72; campaigns is the allowed exception).
- [ ] Effect on Fivetran monthly active rows considered, including any re-sync this triggers.
- [ ] A sync mode change (for example to history mode) is tested on a branch first. It adds row versions and can drop columns models use.

## Path E: Ownership or access

- [ ] Every affected team has approved.
- [ ] `CONTRIBUTING.md` ownership table updated to match.

---

## Testing (every PR)

- [ ] `dbt parse` passes.
- [ ] `dbt build --select state:modified+` (or `+<model>+`) passes.
- [ ] No test was removed or loosened to get a pass.
- [ ] No credentials, tokens or keys in the diff.

<!-- Paste the end of your dbt build output, or link the CI run. -->

## Expected values

<!-- Take these from a run, never from memory: dbt sl query --saved-query q1_sales -->

| Metric | Before | After |
|---|---|---|
| Q1 2026 sales (`q1_sales`) | | |

## After merge

- [ ] Production job run, and the change checked in Catalog (description, owner, lineage).
- [ ] Ask Acme returns the expected value for the affected question.
