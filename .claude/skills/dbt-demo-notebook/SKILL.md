---
name: dbt-demo-notebook
description: Build or update the Jupyter notebook that walks through the dbt commands for the Acme live demo (setup, build, contract failure, Slim CI, freshness, metrics, verification). Use when the demo script, commands or baseline numbers change and the notebook must be kept in step.
---

# dbt demo notebook

`notebooks/dbt_demo_walkthrough.ipynb` is how the presenter runs the demo. It is generated from `scripts/build_demo_notebook.py` in this skill, so edit the script and rebuild. Do not hand-edit the notebook JSON.

## Rebuild
```bash
python .claude/skills/dbt-demo-notebook/scripts/build_demo_notebook.py
```
Run it from the repo root. The script uses only the standard library.

## Rules for the notebook
- One command per cell, with a **Say** line before it that ties the command to an outcome for the audience.
- Cells that edit a model must use the `temporary_edit` helper so the file is always restored, then show `git diff --stat -- models` to prove it.
- Keep `DEMO_RUNBOOK.md` and the notebook consistent: the baseline numbers (498,100 revenue, 646,800 ARR, 3,660 CAC, 1.67 LTV:CAC), the commands and the schema names.
- Mark anything not yet verified on the real stack (the Semantic Layer, dbt State) as "rehearse first". Do not claim it works.
- Never put credentials or key paths with real values in the notebook. Clear outputs before committing: `jupyter nbconvert --clear-output --inplace notebooks/dbt_demo_walkthrough.ipynb`.
- Add a troubleshooting row whenever a new error is hit and fixed.

## After a change
1. Rebuild the notebook.
2. Parse check: `python -c "import json;json.load(open('notebooks/dbt_demo_walkthrough.ipynb'))"`.
3. Run the cells that changed against a real target, or say that you could not.
