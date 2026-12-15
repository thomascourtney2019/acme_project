# Live discovery guide (10-15 min, before any slides or code)

Goal: leave discovery with 3 ranked pains, a team size, and one business goal in the prospect's own words. Everything in the demo is chosen from this list. Do not show the product until you can say "what I heard is...".

## Rules
- Open with one sentence of context, then ask. No slides on screen. Keep a notes pane open (the "What I heard" slide is the capture template).
- Ask open questions, then dig one level: "What happens when that breaks?" "Who finds out first?" "What does it cost you?"
- Playback before you demo: restate pains, ranked, and get a yes.

## Questions by persona
| Persona | Ask | Listen for |
|---|---|---|
| VP of Data / Economic Buyer | What business decision is blocked or late because of data? What would success look like in 12 months? What is the cost of the current approach? | Revenue or cost number, deadline, exec sponsor, budget owner |
| Lead Analytics Engineer / Engineering Manager | Walk me through how a metric gets from source to dashboard. How long do pipelines run, who is paged when they fail? How do you test and deploy changes? | Full refreshes, no tests, hand-run deploys, one person who knows how it works |
| Engineer | What breaks most often? How do you find out a column changed upstream? What takes the longest to change? | Schema drift, long backfills, no lineage, copy-pasted SQL |

## Themes and probes
1. **Goals**: "Which team is next after Marketing? What do they need from the data?"
2. **Pipelines**: "How long does the nightly run take? Is it full refresh? What happens when a source adds a column?"
3. **Metrics and dashboards**: "Does Finance get the same revenue number as Marketing? Who owns the definition?"
4. **Team and governance**: "How many people build models? Who can see what? What do auditors ask for?"
5. **Tooling today**: "Where does the SQL live? Where does it run? Any scheduler or catalog in place?"

## Pain -> module map (what to show, in the order the buyer cares)
| If they say... | Show | Notebook section | Slide |
|---|---|---|---|
| Pipelines are slow or run full refresh every night | Incremental loads: only changed rows | 9 Incremental | d-incremental |
| Sources change and things break | Schema change in Neon, Fivetran sync, models self-heal; contracts | 9 Incremental, 6 Contracts | d-incremental, d-contract |
| Marketing and Finance disagree on numbers | Shared governed models, one metric definition | Metrics section | d-metric, d-foundation |
| Dashboards break downstream | Contracts, tests, freshness, lineage | Contracts, freshness | d-contract |
| Teams step on each other, ownership is unclear | Groups, access, Mesh consumer project | 10 Mesh | mesh |
| Data is stale and nobody knows | Source freshness, recency tests | 9 Incremental | d-incremental |
| Security and governance questions | Roles, key-pair auth, hashed PII, contracts, groups | Objections doc | obj-security |

## Capture template
- Business goal (their words):
- Top 3 pains (ranked):
- Team size / who builds models:
- Current stack:
- Metric or dashboard that hurts most:
- Decision maker / timeline:
- What I will show first:
