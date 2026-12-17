# 40-minute panel: metric drift in AI workflows

Story: Acme Corp employees ask LLM agents for "Q1 Sales" and get different numbers. Root cause (to be said by the panel, not by you): the definition lives in copy-pasted SQL, not in one governed place.

Panel roles (assign on slide 1): Andrew Gallagher = Economic Buyer; Neal Wadhwani = Engineering Manager; Chris Grabosky and Hayley Wilson = Engineers.

## 1. Run of show

| Clock | Min | Segment | Floor | On screen |
|---|---|---|---|---|
| 0:00 | 1.5 | Slide 1: roles and how this works | You | Slide 1 |
| 1:30 | 1.0 | Slide 2: recap of prior discovery, ask for corrections | You, then panel | Slide 2 |
| 2:30 | 11.5 | Live discovery: 5 Whys. No pitch | Panel ~70% | Blank / notes only |
| 14:00 | 0.75 | Slide 3: playback of the root cause in their words | You | Slide 3 |
| 14:45 | 3.0 | Fivetran anchor: managed ingestion, schema drift handled | You, Engineers ask | Fivetran UI |
| 17:45 | 6.0 | dbt DAG and lineage: VS Code, GitHub, lineage | You, Engineers | VS Code, GitHub |
| 23:45 | 0.75 | Slide 4: one definition in code | You | Slide 4 |
| 24:30 | 10.5 | Semantic Layer + Claude Code: drift, then zero drift | Shared | VS Code, terminal |
| 35:00 | 1.25 | Slide 5: next step | You | Slide 5 |
| 36:15 | 3.75 | Close: ROI, adoption, workshop. Decision and feedback | Shared | Slide 5 |

Slides on screen: 1.5 + 1 + 0.75 + 0.75 + 1.25 = **5.25 min = 13%** (limit 10-15%). Discovery, demo and close = 87%.

Rules: if discovery runs long, shorten the Fivetran anchor first, never the Claude Code demo. If the panel interrupts, answer in one sentence and say where it is covered.

## 2. Discovery: the "5 Whys" tree (2:30-14:00)

Goal: the panel says "the SQL lives in a person's script and gets copy-pasted" and "nobody owns the definition". Do not mention dbt, metrics layers or MCP until they do.

Opener (to the room): "Last time we heard people get different Q1 Sales numbers from LLM agents. Walk me through what happens when someone asks for Q1 Sales today."

**Root branch: Chris / Hayley (workflow)**
1. Why do two people get different numbers? Expect: "Different SQL."
2. Why is the SQL different? Expect: "Chris updates a script, runs it, and it gets copied and pasted into prompts and teams."
   - Probe: "How many copies exist? Where do they live? How does a copy find out the original changed?"
3. Why does a copy not follow the original? Expect: "Nothing links them."
   - Probe: "When a source column changes, what happens to the copies?"
4. Why is there no single source? Expect: "Nobody owns the definition; the script is easiest."
   - Probe: "Who decides what counts as a Q1 sale: voids? refunds? fiscal or calendar?"
5. Why does an LLM make it worse? Expect: "The agent writes its own SQL from whatever it was pasted or can see."
   - Probe: "Does the agent see your script or the raw tables? Could two sessions pick different ones?"
   - **Root cause (they say it):** the definition is code copied around, not a governed object an agent must use.

**Maintenance and risk branch: Neal**
- "When Chris changes the script, how does the team find out? What is the review process?"
- "What breaks if Chris is out or leaves?"
- "How would you know an agent used a stale definition?"
- "What would you need to be comfortable letting agents answer finance questions?"
- Chain: no review, no owner, no tests, agent trust risk.

**Business impact branch: Andrew**
- "What did the last conflicting Q1 number cost you: a meeting, a correction, a delayed decision?"
- "Who else sees these numbers: board, investors, auditors?"
- "How much time per month goes to reconciling, and whose?"
- "If agents become the default way people ask for numbers, what is the risk of each one answering differently?"
- Chain: conflicting numbers, lost trust and time, slower decisions, AI adoption stalls.

**Closing the discovery (before slide 3):** "What I'm hearing: the definition of Q1 Sales is a script that gets copied, nobody owns it, and agents amplify the differences. Is that right? What did I miss?" Get a yes from each persona.

Tips: let silence work; write their exact words; if they jump to solutions ask "what would that fix, and what would it leave?"

## 3. Live demo (14:45-35:00)

### 3a. Fivetran anchor (3 min)
Show the Neon to Snowflake connection, sync history, and a new column or table arriving without edits (after `seed/neon_schema_change.sql`). Line: "Ingestion is not where drift comes from, and it stays consistent without custom scripts."

### 3b. dbt DAG and lineage (6 min)
- VS Code: open `models/marts/semantic_layer/semantic_models.yml`, then `mart_finance_revenue.sql`. Terminal: `dbt ls --select +mart_finance_revenue`.
- GitHub: show a pull request diff changing a definition, with tests and the contract.
- Lineage: `dbt docs` locally, or dbt platform Catalog if you set one up. Point: change upstream, tests fail before it reaches an agent.

### 3c. Semantic Layer and Claude Code (10.5 min)
**Show the definition (VS Code).**

```yaml
# models/marts/semantic_layer/semantic_models.yml (excerpt)
semantic_models:
  - name: finance_revenue
    model: ref('mart_finance_revenue')
    defaults: { agg_time_dimension: invoice_date }
    entities:
      - { name: invoice, type: primary, expr: invoice_id }
      - { name: customer, type: foreign, expr: customer_id }
    dimensions:
      - name: invoice_date
        type: time
        type_params: { time_granularity: day }
    measures:
      - { name: total_recognized_revenue, agg: sum, expr: recognized_revenue }

# models/marts/semantic_layer/metrics.yml (excerpt)
metrics:
  - name: sales
    label: Sales
    description: >
      Recognized invoice revenue: paid and open invoices, void excluded,
      before refunds. Calendar quarters. Owner: Finance.
    type: simple
    type_params: { measure: total_recognized_revenue }

# models/marts/semantic_layer/saved_queries.yml
saved_queries:
  - name: q1_sales
    description: The one governed answer to "What were Q1 sales?" (calendar Q1 2026)
    query_params:
      metrics: [sales]
      where:
        - "{{ TimeDimension('metric_time', 'day') }} >= '2026-01-01'"
        - "{{ TimeDimension('metric_time', 'day') }} < '2026-04-01'"
```
Say: "Voids, refunds and the calendar are decisions. They are written once, reviewed in a pull request, and have an owner."

**Before: drift (2 min).** `dbt show --select q1_sales_drift`: four reasonable queries, four numbers: 58,800 / 57,300 / 55,500 / 82,700. Ask Chris: "Which of these is in your script?"

**After: zero drift (5 min).** Two separate Claude Code sessions, each in its own terminal, started from `demo/agent/`. Fresh session each time.
- Session A: `What were Q1 sales?`
- Session B: `How much revenue did Acme book in the first quarter of 2026? Give me the total and the monthly split.`

Expected: both call `query_metrics` and return **57,300**; B also shows 9,800 / 19,600 / 27,900. Ask the panel: "What would it take for these to differ?" Answer: someone changes the definition in git, through review.

**Change the definition (1.5 min, optional).** Edit the `sales` filter on a branch, `dbt parse`, re-ask in a new session: everyone gets the new number at once.

### Setup (Dec 21, never live)
1. `source .venv-mf/bin/activate && pip install -r requirements-mcp.txt`
2. `dbt parse` with dbt Core 1.11 (builds `target/semantic_manifest.json`; the notebook already prepares this).
3. `mf query --saved-query q1_sales` must print 57300. Re-check after running the incremental batch scripts.
4. `cd demo/agent && cp mcp.metricflow.json.example .mcp.json && claude`, approve the project MCP server `metricflow`, run `/mcp` to confirm it is connected.
5. Run both prompts once; keep a screenshot of each result.

### Hosted route (needs dbt platform)
The dbt MCP server's Semantic Layer tools need a dbt platform host, token and production environment ID. With a project that has the Semantic Layer configured, copy `demo/agent/.mcp.platform.json.example` to `demo/agent/.mcp.json` instead, set the values in your shell (never commit tokens), and the same prompts should work. Not set up here; creating a dbt platform trial is your decision.

### Fallback plan
| Failure | Do |
|---|---|
| LLM slow or rate-limited | Run `mf query --saved-query q1_sales` and `mf query --metrics sales --group-by metric_time__month` in the terminal: "this is what the agent calls". |
| MCP not connecting | Same, plus the rehearsal screenshots. |
| Snowflake or network down | Use rehearsal screenshots and the slide; explain, then go to the close. |
| Agent answers differently | Show its tool calls: it left the governed path (no `query_metrics`). Re-ask in a new session. |

## 4. Closing talk track (36:15-40:00)

**Andrew (ROI).** "Success: one number for Q1 Sales in every tool and agent, less time spent reconciling, and agents you can trust with finance questions. In a 30-day POC we measure conflicting definitions removed, hours per month spent reconciling, and agent answers that match the governed metric. You set the thresholds."

**Neal (adoption and risk).** "Marketing already uses dbt, so there is no new platform to learn. Definitions go through pull requests with tests, contracts stop breaking changes, and a guardrail keeps agents on governed metrics. Watch two things: fiscal-calendar and refund policy need a Finance owner, and hosted Semantic Layer features depend on plan."

**Chris and Hayley (peer enablement).** "A two-hour workshop where Marketing's dbt practitioners walk you through their workflow, then you pair on moving one of your SQL scripts into a model and a metric."

**Ask.** "Can we hold that workshop in the next two weeks and agree the 30-day POC success criteria with Andrew in the same session?" Then ask for feedback.

Out-of-role asks (brief): a joint demo environment, one technical story, a pilot playbook.

## 5. Status and caveats
- Verified on a DuckDB test copy with dbt Core 1.11 and MetricFlow: `sales` and `q1_sales` return 57,300; the full build passes 81 steps.
- The local MCP server was tested with an MCP client over stdio, not inside Claude Code.
- Not verified: Snowflake, the Fivetran job, dbt 2.0 (Fusion) parsing of the new saved query, and the hosted dbt MCP Semantic Layer path.
