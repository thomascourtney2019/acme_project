# Instructions for AI agents working in this repository

Read these two files before you change anything:

1. [CONTRIBUTING.md](CONTRIBUTING.md): how changes are proposed, reviewed and approved.
2. [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md): how the project is built, the conventions, the commands and the things not to break.

Rules that apply to every change:

- Never commit credentials, tokens, private keys or `profiles.yml`. Use environment variables.
- Do not change a metric definition, the `recognized_revenue` rule or a model's group without the owner's review (see CONTRIBUTING.md).
- Do not remove or weaken a test to make a build pass. Fix the cause, or explain why the test is wrong.
- Do not remove the `_fivetran_deleted` filter from staging models.
- Make changes on a branch and open a pull request. Do not push to `main`.
- Run `dbt parse` and `dbt build` (or say plainly that you could not) before you call a change finished.

Exception: the demo agents under `demo/` have their own `CLAUDE.md` rules and do not use these guides. The governed agent in `demo/agent/` answers metric questions through the Semantic Layer only. The ungoverned agent in `demo/agent_raw/` is deliberately not allowed to read this project.
