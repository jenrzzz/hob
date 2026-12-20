# intentions

*The hob does the chores for a bowl of milk. Forget the milk and it is the
hob who decides what happens to the butter.*

**Status.** Built 2026-12-14: the two tables, the `Intentions` module, the
three `intentions.*` capabilities (and MCP tools), the weekly schedule, and
`hob:intentions:*`. The stake's rail was built 2026-12-15 (the last
section): recipients, the grace and its dispute, payment by donation form
with a card the paying agent never sees. **Nothing is paid until hob is
armed** with a card and a weekly cap, and until an intention names where
its stake goes; until then a broken week's stake is only written down
(`stake_state: "logged"`). No payment has been made against a real form
yet.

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
             witnesses, forfeit_to, arbiter, starts_on, ends_on, judged_this_week,
             pending: [{ <the terms that change>, in_force_from }], realm }

verdict    { id, intention, week, week_ends, value, outcome: kept | broken | unmeasured,
             threshold, direction, unit, stake_owed, currency,
             stake_state: none | logged | owed | paid | waived | burning | burned | defaulted,
             stake_due_at, dispute, ruling: { ruling, by, reason }, paid_to, receipt, burn_tx, failed_attempts,
             evidence, judged_by, judged_at, realm }
```

| capability | kind | does |
|---|---|---|
| `intentions.list` | read | every intention in sight with its terms this week, what is waiting, the latest verdicts, and `due` when last week has none |
| `intentions.set` | act, **a person confirms** | make one, or change one by name; it belongs to whoever confirms |
| `intentions.verdict` | act | a witness reports last week's number and its evidence; hob decides and tells everyone |
| `intentions.recipients` | read | where a stake can go, and whether hob is armed |
| `intentions.recipient.set` | act, **a person confirms** | add a recipient, or enable, disable, or re-cap one |
| `intentions.stake.dispute` | act, **a person confirms** | the person says the count was wrong, in the grace |
| `intentions.stake.rule` | act | the arbiter waives a stake or upholds a disputed one |
| `intentions.stake.begin`, `.fill`, `.settle` | read, act, act | the payer's three steps ("Paying it") |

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

## The stake

Money a person can talk their way out of owing is not on the line. So a
broken week's stake goes somewhere the person would hate to fund, without
anyone being asked, and the only way out is somebody else's to give.

### Where it goes

A **recipient** is a `stake_recipients` row: a committee, its donation
form, and the `domains` a payment visit may touch (the form's own host,
and its payment processor's when that is elsewhere). A person adds one
(`intentions.recipient.set`, a person confirms; or
`hob:intentions:recipient`). What it is never changes: a name cannot be
pointed at a friendlier cause, only disabled.

An intention pays only the recipients its own `forfeit_to` names, and may
name an `arbiter`. Both are terms, so the delay holds them too:

| change | in force from |
|---|---|
| naming recipients for the first time | the week in progress: it arms the stake |
| any other change to `forfeit_to` | the first Monday at least 7 days out |
| gaining or changing an arbiter | the same |
| removing the arbiter | at once |

A committee cannot be sent coins at an address: a contribution carries the
contributor's name, address, employer, and a declaration that the money is
theirs, and above 200 USD to one committee in a cycle it is public record.
`yearly_cap` on a recipient keeps hob under whatever line the person
picks, and stakes are spread: the recipient least tried for this stake,
then least paid this year, goes first.

### The grace

```
broken verdict ──▶ owed ──(24 h)──▶ payable ──▶ paid
                    │                   │
                    │ dispute           └──(3 days of failed forms)──▶ burning ──▶ burned
                    ▼                                                   │
              held for the arbiter, at most 72 h from the verdict      └─ could not burn ──▶ defaulted
                    │
        waive ──▶ waived          uphold, or no ruling ──▶ payable
```

- A stake is **owed** the moment the week is judged broken and **payable**
  24 hours later. The Monday message says when.
- In those 24 hours the person may **dispute** the count, once
  (`intentions.stake.dispute`; a person confirms, and it must be theirs).
  That holds the payment for the arbiter, until 72 hours after the
  verdict. With no ruling it is paid: an arbiter who does not answer is
  not a way out.
- Only the **arbiter** named in that week's terms can **waive** a stake
  (`intentions.stake.rule`), disputed or not. With no arbiter there is
  nobody to dispute to and nothing waives it.

The arbiter may be an agent acting for a person (Marley, for Tessa). Its
rule's guidance should say whose word it rules on, and that the person who
owes the stake is not that person.

### Paying it

`StakeSweepJob` runs every 15 minutes. For each stake past due it queues
one mission for the **payer**: the agent that judges on Mondays
(`hob:intentions:watch`). The payer:

1. asks `intentions.stake.begin`: the amount, the recipient, its domains,
   and the contributor's details (`HOB_STAKE_CONTRIBUTOR`);
2. opens the form with `browse.open`, shut in to exactly those domains
   ([BROWSE.md](BROWSE.md));
3. fills in the amount and the contributor itself;
4. asks `intentions.stake.fill` for each card field, by the field's ref;
5. submits once and reports `intentions.stake.settle`: `paid` with the
   confirmation the page gave, or `failed` with what happened.

**The payer never sees the card.** `intentions.stake.fill` names a field
(`card_number`, `card_expiry`, `card_cvc`, ...) and hob types the value
(`Browse.type_secret`). It is typed only when the tab is on one of the
verdict's recipients' own domains, in a session the payer opened with
those domains and no others, for a stake that is due. From then on the
session remembers which fields hold a secret, every page it returns has
those values taken out however the page spaces them, and it takes no
screenshots. If the value can no longer be looked up, the page is not
shown at all.

A `failed` report is written on the verdict and the sweep tries again six
hours later, at the next recipient when there is one. Three days past due
with no form taking it, the stake is **burned** (below). Only when it
cannot be burned either is it **defaulted**: the person, the witnesses and
the arbiter are told why, that it is still owed, and to collect it by
hand. A page that changed is never what lets the person off.

### Burning it

When the forms run out, hob sends the stake as USDC on Base from a
**burn wallet** to `0x000000000000000000000000000000000000dEaD`, an
address nobody holds the key to. Nobody gets it. No agent and no page is
involved: the sweep (`Intentions::Burn`) signs and sends one ERC-20
transfer itself.

- **Written before it is sent.** The signed transaction, its hash and its
  nonce go on the verdict (`burning`) before it is broadcast. From then on
  it is only ever sent again as it is, never signed afresh, so it can land
  once at most. Each sweep reads the chain: when it lands the stake is
  `burned` and everyone watching gets the transaction's link.
- **Not while a payment may be going through.** If the payer still holds
  the payment mission, or a session it typed the card into is still open,
  the burn waits. If that lasts a day past the deadline the stake is
  `defaulted` instead, because spending twice is worse than waiting.
- **What makes it default:** no `HOB_STAKE_BURN_KEY`; a stake not in USD;
  the weekly cap (burns count against it like payments); a wallet short of
  USDC or of ETH for gas; a node on the wrong chain; the chain rejecting
  the transfer; another transaction from the wallet taking its nonce; or
  the node not answering for a day.

The signing is hob's own (`app/services/evm`: Keccak-256, RLP, secp256k1
through OpenSSL, EIP-1559). Its tests hold vectors checked against
ethers.js.

### Arming it

```
HOB_STAKE_CARD='{"number":"...","exp_month":7,"exp_year":2029,"cvc":"...","zip":"...","name":"..."}'
HOB_STAKE_CONTRIBUTOR='{"first_name":"...","last_name":"...","email":"...","phone":"...","address":"...",
                        "city":"...","state":"..","zip":"...","employer":"...","occupation":"..."}'
HOB_STAKE_WEEKLY_CAP=100
HOB_STAKE_BURN_KEY=<64 hex digits>        # optional: burn what no form takes
HOB_STAKE_BURN_RPC=https://mainnet.base.org   # optional: the node, this by default
```

As runtime secrets, on the app that uses each. The card and contributor
go on the **web** app only: capabilities run there, so it is where the
card is typed. The weekly cap goes on **both** web and **jobs**: the sweep
runs in jobs and reads it. The burn key (and its RPC) goes on **jobs**
only, where the sweep burns.

The card should be one made for this and nothing else, with its own hard
limit: that limit is the real fence, and `HOB_STAKE_WEEKLY_CAP` (the most
paid or burned in any 7 days) is the second. Without both a card and a
cap, hob is not armed and every stake is `logged`.

The burn wallet is the same idea in USDC: make a key for it and nothing
else (`bin/rails hob:intentions:burn_wallet` prints one and its address),
set the key, and send the address USDC on Base and a little ETH for gas
(a transfer costs a fraction of a cent). Its balance is its fence: hob
never burns more than the wallet holds. `hob:intentions:stakes` shows the
address and what it holds.

```
bin/rails "hob:intentions:recipient[badpac,https://secure.example.org/donate]" TITLE='Bad PAC' DOMAINS=pay.example.com YEARLY_CAP=200
bin/rails "hob:sentinel:policy[skipsy,intentions.recipients,allow]"
bin/rails "hob:sentinel:policy[skipsy,intentions.stake.begin,allow]"
bin/rails "hob:sentinel:policy[skipsy,intentions.stake.fill,allow]" LIMITS='{"per_day":30}'
bin/rails "hob:sentinel:policy[skipsy,intentions.stake.settle,allow]"
bin/rails "hob:sentinel:policy[marley,intentions.stake.rule,allow]" GUIDANCE="Marley rules for Tessa, on Tessa's word and nobody else's."
bin/rails hob:intentions:stakes          # armed? who pays? what is owed?
```

The payer also needs `browse.open` and `browse.act` in a browser whose
domains include the recipients'. These are `allow`, not `confirm`: the
point is that nobody is asked.

### What it does not do

- **It takes the payer's word that a form confirmed.** `paid` is the
  agent's report of a confirmation page. The card's own statement is the
  check, and nothing reconciles the two yet.
- **It does not hold against the person who runs the house.** They can
  unset the card. The delay is for a change of heart, not a determined
  one; the card's separate account is what makes the money already spent.
- **The amount is the payer's to type.** hob checks the stake against the
  weekly cap before the visit, not what the form was told to charge. The
  card's own limit is what bounds a mistyped amount.
- **Forms differ.** A captcha, a card field inside a frame the snapshot
  cannot reach, or a processor on a domain nobody listed ends in `failed`,
  and after three days in a burn (or `defaulted`). Try each recipient's form by hand
  before trusting it with a stake.
- **A burn is public and permanent.** The transfer is on Base for anyone
  to see, from the burn wallet's address. Nobody can take it back,
  including hob.
- **The burn key sits in the web app's environment**, like the card. Keep
  in the wallet only what a few weeks of stakes need.
- **USDC is Circle's.** It can freeze an address. If it ever froze the
  burn wallet, burns would be rejected and the stakes defaulted.
- **The declarations are the person's.** A contribution form asks the
  giver to affirm things (citizenship, own funds, not a federal
  contractor). The payer ticks them on the person's standing instruction,
  so they must be true of the person.
