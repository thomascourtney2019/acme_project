# Discovery recap and room-reading guide

The brief says discovery calls already happened. You do not interview the panel. You recap in two minutes, ask for corrections, then demo. The panel has not met you, so the recap is also how you earn credibility.

## The recap (invented for the exercise; keep it consistent)
- **Business:** Finance and Operations reconcile revenue by hand; Finance and Marketing quote different numbers for the same quarter.
- **Pipelines:** nightly full refreshes, hand-built extracts, surprises when a source adds a column.
- **Team and risk:** small analytics team, no tests, unclear ownership, board-reporting deadline this quarter.
- **Proof at home:** Marketing already runs on Fivetran + dbt and wants Finance on the same foundation.

Say: "Here is what we heard on the calls. What did I get wrong or miss?" Then stop and listen. Adjust the next slides if corrected.

## Three personas, three questions
| Persona | Question | Where they get it |
|---|---|---|
| Economic buyer | What do we get, how soon, what does it cost? | Impact, ROI, pilot |
| Engineering manager | Does it fit, will teams adopt it, what are the risks? | Contracts, groups, Mesh, risk slide |
| Engineer | How does it actually work, what breaks? | Live modules A-F |

## Reading the room (cheap probes during the demo)
- Buyer leans in on cost: shorten mechanics, go to impact and ROI.
- Engineer pushes on mechanics: stay in the product, show a failure.
- Manager asks about ownership or risk: show groups, contracts and the Mesh consumer.
- Anyone goes quiet: ask "Which of these would matter most for your team this quarter?"

## Optional light check-ins (1 question each, never an interview)
- "Is the board-reporting deadline still the driver?"
- "Who would own these models day to day?"
- "Is Snowflake staying your warehouse?"
