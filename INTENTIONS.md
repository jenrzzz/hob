# intentions

*The hob does the chores for a bowl of milk. Forget the milk and it is the
hob who decides what happens to the butter.*

**Status.** Built 2026-12-14: the two tables, the `Intentions` module, the
three `intentions.*` capabilities (and MCP tools), the weekly schedule, and
`hob:intentions:*`. **No stake is paid yet.** A broken week's stake is
written down (`stake_state: "logged"`) and nothing moves. The rail is the
last section, and is not built.

A person trying to change a habit has used every habits app there is. What
they have not had is someone else holding the count, and something real
riding on it. hob already has the someone else: the household's agents,
who can read where the count lives (`kat.activity`, the calendar, the
budget) and who answer to the sentinel, not to the person. So:

- **An intention** is a person's weekly promise: a number, a line it must
  stay at or under (`at_most`) or reach (`at_least`), how the number is
  measured, a stake a broken week costs, a reward a kept one earns, and
  the **witnesses** watching.
- **A verdict** is how one week went. A witness reports the number and
  where it came from. hob, not the witness, says kept or broken, by the
  terms that week was lived under. One verdict a week, never changed.
- **The terms get harder at once and easier only after a week.** That
  rule is the whole point, and it is the next section.

## The delay

The person who set the intention also runs the house. An intention they
can loosen on Sunday night is a suggestion. So every change to the terms
takes effect at a week's edge, and which edge depends on which way it
goes:

| change | in force from |
|---|---|
| a stricter threshold, a larger stake, another witness | the week in progress |
| a looser threshold, a smaller stake, a witness removed | the first Monday at least 7 days out |
| another measure, unit, currency, or direction | the same: hob cannot rank them, so they count as looser |
| ending it (`ends_on`) | no sooner than that same Monday |
| title, reward, pushing an end later or removing it | at once |

Weeks run Monday to Sunday in `HOB_TIME_ZONE` and are named by their
Monday. A loosening asked for on Wednesday the 16th is in force from
Monday the 28th: the week in progress and the next are both lived under
the old terms. Changes are kept as `amendments` (`{ from, terms }`) beside
the terms the intention started with, so a verdict for any week reads the
terms of that week whenever it is written. The latest word on a term
replaces whatever was waiting for it, and saying the terms in force again
cancels a loosening that has not landed.

This holds against a change of heart, which is what it is for. It does not
hold against the person opening a database console, and is not meant to.

## Witnesses

An intention needs at least one, and nobody is their own. Only a witness
may report a week's number, and every witness hears the verdict on their
channel (`Notify.principal`), as does the person.

**Every witness must be cleared for the intention's realm.** An intention
about something `personal` cannot be witnessed by a `household` agent or
person: they could not see it. Setting it at `household` so they can is a
disclosure the person makes on purpose, title and measure and all, and hob
refuses rather than choosing for them.

## The contract

```
intention  { id, name, whose, title, direction, threshold, unit, measure, stake, currency, reward,
             witnesses, starts_on, ends_on, judged_this_week,
             pending: [{ <the terms that change>, in_force_from }], realm }

verdict    { id, intention, week, week_ends, value, outcome: kept | broken | unmeasured,
             threshold, direction, unit, stake_owed, currency,
             stake_state: none | logged | paid | burned,
             evidence, judged_by, judged_at, realm }
```

| capability | kind | does |
|---|---|---|
| `intentions.list` | read | every intention in sight with its terms this week, what is waiting, the latest verdicts, and `due` when last week has none |
| `intentions.set` | act, **a person confirms** | make one, or change one by name; it belongs to whoever confirms |
| `intentions.verdict` | act | a witness reports last week's number and its evidence; hob decides and tells everyone |

A new intention is first judged for the next full week unless `starts_on`
says this one. Only the week just ended can be judged. `value: null` is
**unmeasured**: the source was down, the number could not be found. It
costs nothing, on purpose: a stake is never taken on a guess, and a judge
is told never to make one.

At the line is kept: `at_most 10` with 10 is kept, `at_least 3` with 3 is
kept.

## Setting it up

```
bin/rails hob:capabilities:sync                                   # boot does this too
bin/rails "hob:sentinel:policy[skipsy,intentions.list,allow]"
bin/rails "hob:sentinel:policy[skipsy,intentions.verdict,allow]"
bin/rails "hob:sentinel:policy[skipsy,kat.activity,allow]"        # or whatever the measures read
bin/rails "hob:sentinel:policy[marley,intentions.list,allow]"
bin/rails "hob:intentions:watch[skipsy]" TZ_NAME=America/Los_Angeles   # Mondays at 8: judge last week
bin/rails hob:intentions:list
```

`intentions.set` needs no rule to be asked for: only a person can approve
it, whatever the rules say. A person's own assistant sets one directly
(`intentions_set`, [CLAUDE_CODE.md](CLAUDE_CODE.md)).

The Monday mission (`Intentions::WATCH_BRIEF`) tells the judge to list
what is due, measure each exactly as its `measure` says, report it, post
the verdicts to the board's `intentions` thread, and tell the person.

## The stake (not built)

What is decided, 2026-12-14:

- **Escrow.** The stake is put up ahead of time, in a wallet hob can only
  forfeit from, so a broken week costs money already gone from the
  person's hands. Its balance is the most that can ever be lost.
- **Where it goes.** Political committees the person would hate to fund,
  through their donation forms, driven with the browser
  ([BROWSE.md](BROWSE.md)). A committee cannot be sent coins at an
  address: a contribution carries the contributor's name, address,
  employer, and a declaration the money is theirs, and above 200 USD to
  one committee it is public record.
- **If the form fails, the stake is burned.** A page that changed must
  never be what lets the person off.

What is not decided: which committees; which chain and coin; whether the
wallet is a contract (hob's key can only forfeit, the person withdraws
only after an end date or with a second signature) or a plain wallet the
person promises not to touch; and whether a verdict has a day of grace for
the person to dispute the measurement before the stake moves.

What must be true when it is built:

- It pays only for a `broken` verdict, once, and writes `paid` or
  `burned` on that verdict. Never for `unmeasured`.
- The paying capability is not `confirm`: the point is that nobody is
  asked. It is `allow` with a hard cap a week, and the cap is the rule's,
  not the agent's.
- Until then every verdict says `logged`, and the Monday message says
  "logged, not paid" so nobody mistakes the rehearsal for the thing.
