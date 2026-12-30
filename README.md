# hob

The household spirit: a personal LLM substrate. One backing service through
which every LLM interaction in the household flows — providers, conversations,
personas, memory, tools, compute, voice. See [DESIGN.md](DESIGN.md) for the
full design, [CHATELAINE.md](CHATELAINE.md) for the chat frontend,
[SENTINEL.md](SENTINEL.md) for how outside agents get in,
[TODOS.md](TODOS.md) for the household's todos,
[BUDGET.md](BUDGET.md) for its budget, [CALENDARS.md](CALENDARS.md) for its
calendars, [MAIL.md](MAIL.md) for its mail, [TEXTS.md](TEXTS.md) for its
text messages, [NOTES.md](NOTES.md) for its notes, [RECORDS.md](RECORDS.md) for what
its agents keep, [PEOPLE.md](PEOPLE.md) for who it knows,
[SITUATION.md](SITUATION.md) for each person's present moment,
[MEMORY.md](MEMORY.md) for what its personas remember and who they are becoming, mise's `docs/HOB.md` for its kitchen,
[WARD.md](WARD.md) for the watch it keeps over the household's exposure,
[THREATS.md](THREATS.md) for the threats it is told about,
[SCHEDULES.md](SCHEDULES.md) for its clock,
[INTENTIONS.md](INTENTIONS.md) for the promises its people make and who holds them to it,
[OIDC.md](OIDC.md) for giving an app sign-in,
[METRICS.md](METRICS.md) for what the household counts and which way it wants each number to go,
[ARTIFACTS.md](ARTIFACTS.md) for what its agents make for a person to read, redline and answer,
[LOCATIONS.md](LOCATIONS.md) for where a person has been, which only they can read,
[DAYBOOK.md](DAYBOOK.md) for their days in words, and where they are now, for the agents they allow,
[BROWSE.md](BROWSE.md) for the household's browser,
[HTTP.md](HTTP.md) for the requests hob makes to the web for an agent,
[SHELL.md](SHELL.md) for the machines an agent may run commands on,
[CODE.md](CODE.md) for the building an agent hands to Claude Code,
[IRC.md](IRC.md) for the IRC its agents and personas talk on,
[CASTS.md](CASTS.md) for the shows it produces and the voice it does it with,
[DISPLAY.md](DISPLAY.md) for its e-ink screens and readers (a proposal),
[HOME.md](HOME.md) for its page in a browser, every board at once,
[EGRESS.md](EGRESS.md) for the household's other address (a proposal), and
[CLAUDE_CODE.md](CLAUDE_CODE.md) for how a person's own assistant gets in.

## Running

Rails 8 API + Postgres 16 with pgvector. Row-level security enforces realm
clearance from day one, so the app must connect as a non-superuser role.

```sh
bin/rails db:prepare db:seed   # seeds print a dev API key once
ANTHROPIC_API_KEY=sk-... bin/rails server
```

In production the clock ([SCHEDULES.md](SCHEDULES.md)) is a second
process from the same image, `bin/jobs` (Solid Queue: the schedule tick
every minute, the ward's hourly sweep), with the app's environment and
the queue database (`hob_production_queue`) the app's `db:prepare`
loads. Keep `SOLID_QUEUE_IN_PUMA` unset. Each container's healthcheck is
in the Dockerfile (the web one's `/up`, the jobs one's
`bin/jobs-healthcheck`, which reads Solid Queue's heartbeats over
`QUEUE_DATABASE_URL`); leave Coolify's own health check off on both apps,
since an enabled one replaces the Dockerfile's. Schedules made by rake read
their times in `HOB_TIME_ZONE` (an IANA zone, default UTC). Upkeep
discovery reads `HOB_UPKEEP_OWNERS` (the GitHub owners whose repos on
Coolify the forge keeps current) and `HOB_FORGE_PRINCIPAL` (default
`forge`). The red-branch watch reads `HOB_GITHUB_TOKEN` (read access to
checks, commit statuses, and metadata on those repos). Code TODOs
(CODE_TODOS.md) reads `HOB_CODE_TODOS_LIST` and
`HOB_CODE_TODOS_GITHUB_TOKEN` (contents read).

Coolify keeps each app's environment separately, so a secret a backend row
names (`key_env`, `url_env`) has to be set on both apps. As `bin/jobs`
starts it checks every enabled row (`MissingSecrets`): what isn't set there
goes to its log with the rows that need it, and to Sentry and
`HOB_NOTIFY_URL` by variable name. The jobs start either way. Variables hob
reads by name rather than through a row are not checked.

`HOB_OCR_URL` and `HOB_OCR_KEY` point hob at lorgnette
([mac/lorgnette](mac/lorgnette/README.md)), which reads scanned and
photographed mail attachments on a Mac in the house. Optional: without them
those attachments have no text.

Providers resolve API keys from env at request time (`ANTHROPIC_API_KEY`,
`HOB_OPENAI_COMPAT_KEY` + `HOB_OPENAI_COMPAT_BASE`, `GCLOUD_API_KEY` for the
`gemini` provider, which speaks Google's own API). A model role with no
available provider fails with a 422, and new models are config rows in
`model_roles` — never code changes. At the box, `hob:provider[openrouter,
openai_compat,HOB_OPENROUTER_KEY,https://openrouter.ai/api/v1]` registers a
provider (an env var's name, never the key), `hob:role[grok,openrouter,
x-ai/grok-4.5] PARAMS='{"max_tokens":4096}'` makes a role on it, and
`hob:roles` lists them. A Gemini link's params are Gemini's
own (`{"generationConfig":{"thinkingConfig":{"thinkingLevel":"high"}}}`),
except `max_tokens`, which becomes `maxOutputTokens`.

With `SENTRY_DSN` set, errors go to Sentry: unhandled ones, and the ones hob
rescues and carries on from (a failed stream, a sentinel request or petition
that errored, a ledger write, a ping that didn't go out). Events carry the
principal, surface, and clearance, never request bodies, query strings, or
SQL (`config/initializers/sentry.rb`). An exception's own message does go.

## Onboarding a surface

Every app that talks to hob is a *surface* with its own API key. hob mints
the key and hands it to the app itself, so the raw token goes from hob's
database into the app's environment on Coolify and is never shown to anyone.
From hob's terminal in Coolify:

```sh
bin/rails "hob:provision[airing,<coolify app uuid>]"            # clearance personal, principal jenner
bin/rails "hob:provision[kat,<uuid>,intimate]"                   # a higher-clearance surface
RESTART=0 bin/rails "hob:provision[parboil,<uuid>]"              # set the env, don't restart
```

The app receives `HOB_URL`, `HOB_ADDR` and `HOB_KEY` and is restarted.
Re-running rotates the key: the new one is pushed first, then the surface's
older keys are deleted. hob needs these in its own environment:

| var | value |
|---|---|
| `COOLIFY_URL` | the Coolify instance, e.g. `https://cool.example` |
| `COOLIFY_TOKEN` | an API token with write access to the target apps |
| `HOB_CLIENT_URL` | the name surfaces call hob by, e.g. `https://hob.example.com` |
| `HOB_CLIENT_ADDR` | optional: hob's tailnet address; surfaces pin the connection to it (`Hob::Client` `ipaddr:`) so calls never leave the tailnet while the certificate check stays on the public name |

## Admin

`/admin` opens on hob at a glance: what is waiting on you (held requests,
petitions, ward proposals, frozen agents) first, then the ward's checks,
findings and live threats, missions in hand and failed, the sentinel's
last day, model usage and cost, the schedules coming due (and any that
are skipping), open people loops, your own situation, the agents' board,
and how much of everything hob holds. It only shows, and links to the
admin page that acts where there is one.

`/admin/principals` is the keys page. It lists principals and their keys. It mints a key (shown once), rotates one (a new
key for the surface, then its older ones go), revokes one, and adds a
principal or deletes one that was never used: what `hob:key` and `hob:agent` do from a terminal. A rotated or revoked key stops working immediately.
A surface onboarded with `hob:provision` should be re-provisioned instead,
so its app gets the new key.

`/admin/sentinel` lists the requests and petitions waiting on a person,
and decides them: what `hob:sentinel:pending`, `:decide` and `:petition` do.
The notification for a held request or petition links there. A petition
that widens or narrows an already-held capability's guidance shows what it
currently holds alongside the decide form.

`/admin/grants` lists every agent's capability grants (`sentinel_policies`)
and their guidance; a grant's own page edits the guidance text and shows its
full history — who changed it, when, and whether a petition or this page
did it (SENTINEL.md, "Policies").

`/admin/usage` is every gateway call, kat's LLM Usage view rebuilt on the
ledger: spend per hour/day/week stacked by operation, role, model or
surface (or call counts), with breakdowns by who called and which tools the
model asked for, all filterable, and refusals and failures counted apart.
A call's own page shows why it stopped, what the model said back (kept even
when it refused or its structured reply didn't parse, which the DAG doesn't
keep), its tool calls with the results that answered them, the exact prompt
from its snapshot, any retries of that prompt, and the other calls for the same
ref. What a call *said* (`usage_payloads`) is realm-scoped like the
snapshot it answers. Its cost is not, so the totals never depend on who's
looking.

`/admin/gofer_keys` widens or narrows a gofer browsing key's domain
allowlist without rotating its token (BROWSE.md, "gofer"). "Load" prefills
from what gofer says a browser row's own key's domains are now; gofer has
no endpoint to read an arbitrary key by name, so anything else starts
blank. Every accepted change is logged (`GoferKeyChange`), with what hob
last saw as the "before". Needs `GOFER_ADMIN_TOKEN` in hob's own
environment — a credential separate from any browser row's own key, never
sent to the browser.

`/admin/herald_keys` changes a herald key's permissions (read, send) and
scope (chats, people) without rotating its token (TEXTS.md, "Changing a
key"). Picking a herald lists its keys as herald has them now, and "edit"
prefills the form from one. Every accepted change is logged
(`HeraldKeyChange`), with herald's own answer as the "before". Needs
`HERALD_ADMIN_TOKEN` in hob's own environment, separate from every text
backend's key.

The companion app (clients/ios) signs in through the same page: it opens
`/app/sign_in` in a browser sheet, you confirm, and it trades a one-time
code for a key of its own (`app:<device>`) at `POST /v1/app_sessions`.

People sign in through the household's OIDC provider (Pocket ID, with
passkeys). Sessions last at most 12 hours. Only a person (`kind: human`)
linked to their provider identity gets in:

```sh
bin/rails "hob:link[jenner,<sub>]"   # the sign-in page shows the sub when it isn't linked yet
bin/rails "hob:link[jenner,]"        # unlink; ends their sessions
```

| var | value |
|---|---|
| `HOB_OIDC_ISSUER` | the provider's issuer, e.g. `https://id.example.com` |
| `HOB_OIDC_CLIENT_ID`, `HOB_OIDC_CLIENT_SECRET` | hob's client at the provider |
| `HOB_CLIENT_URL` | hob's public URL; the callback is `$HOB_CLIENT_URL/auth/oidc/callback` |

Without `HOB_OIDC_ISSUER`, development signs in by principal name through
a plain form.

## Outside agents: the sentinel

An external AI (Meta's Muse, say) gets an *agent* key, which reaches only
the sentinel and the mission queue — never the model-facing API. It asks
for capabilities; policy allows, denies, has an LLM reviewer judge, or
holds the request for a person; hob does what was allowed at the agent's
clearance and writes it all down. Missions are the other direction: work
the household queues for an agent that can only poll. When nothing on
offer fits, the agent *petitions* for it: the steward grants an existing
capability it can be trusted with, has the forge (Claude Code in a fresh
sandboxed workspace) build a new one as a pull request for you to merge, or
pings you.

```sh
bin/rails "hob:agent[muse,household]"                    # an agent principal + key, shown once
bin/rails "hob:sentinel:policy[muse,*,review]" GUIDANCE="Muse plans Tessa's week; nothing private."
bin/rails "hob:sentinel:policy[muse,hob.complete,allow]" CONSTRAINTS='{"role":["cheap-classifier"]}' LIMITS='{"cost_per_day":2}'
bin/rails "hob:sentinel:charter[muse,allow]" GUIDANCE="Grant planning reads; ask me about anything private." LIMITS='{"builds_per_day":2}'
bin/rails "hob:forge:setup[forge]"                        # the builder's key; then HOB_URL= HOB_KEY= CODER_URL= CODER_SESSION_TOKEN= bin/forge --coder
bin/rails hob:sentinel:pending                            # requests and petitions a person needs to decide
bin/rails "hob:sentinel:decide[<id>,allow]"
bin/rails "hob:sentinel:petition[<id>,grant]" EFFECT=review
```

Model prices are rows, not code: `bin/rails "hob:price[claude-opus-5,5,25]"`
sets one (USD per million tokens, cache rates defaulting to 0.1x and 1.25x
of input) and reprices the ledger rows it covers; `bin/rails hob:prices`
lists them with the models the ledger has seen unpriced. Every ledger row
carries `cost: null` rather than zero until its model has a price, and
`GET /v1/usage` reports `priced: false` while any such row is in view.

`HOB_NOTIFY_URL=https://ntfy.sh/<topic>` (plus `HOB_NOTIFY_TOKEN` for a
protected topic) makes hob ping you when a
petition needs a person, a build starts, a PR is ready, or a build fails.
Each principal can also have a channel of its own, `bin/rails
"hob:channel[skipsy,https://ntfy.sh/hob-skipsy]"`: a mission queued for it
is announced there, and a mission it queued reports its outcome there. Two
agents on one household get two channels, so neither wakes for the
other's work; `hob:channel` with no arguments lists them.

[SENTINEL.md](SENTINEL.md) is the design; [MUSE.md](MUSE.md) is the
connector brief an outside agent reads to wire itself up.

The same pings reach your phone through the companion app in
[clients/ios](clients/ios/README.md): a petition or request that needs a
person arrives as a push notification and opens in the app, where you
comment and grant, build, allow, or deny. The app registers its phone with a
person's key (`bin/rails "hob:key[jenner,phone]"` mints one); hob sends
through APNs with the same token-auth key kat uses:

| var | value |
|---|---|
| `APNS_KEY` | the `.p8` contents (newlines may be `\n`-escaped, collapsed or quoted; or `APNS_KEY_PATH`) |
| `APNS_KEY_ID` | the key id from the developer portal |
| `APNS_TEAM_ID` | the team id |
| `APNS_BUNDLE_ID` | `place.amber.hob` (the default) |

```
POST /v1/sentinel/requests             { capability, arguments, reason, mission }
                                       → { id, status: completed|denied|pending|executing|failed,
                                           decision, decided_by, rationale, result, error }
GET  /v1/sentinel/requests/:id?wait=25 long-poll until settled
POST /v1/sentinel/requests/:id/decide  { decision: allow|deny, rationale }      (a person)
GET  /v1/prices · PUT /v1/prices/:model { input, output, cache_read, cache_write, note }   USD per million; a PUT reprices the ledger (a person)
GET  /v1/sentinel/capabilities         what this agent may ask for, and the effect to expect
POST /v1/sentinel/petitions            { want, capability, arguments, reason, mission }
                                       → { id, status: granted|pending|building|proposed|denied, capability, effect, rationale }
POST /v1/sentinel/petitions/:id/decide { decision: grant|build|deny, effect, constraints, guidance }  (a person)
GET/POST/PATCH/DELETE /v1/sentinel/policies · POST /v1/sentinel/capabilities   (a person)
POST /v1/missions/lease                { wait, lease } → the next mission + lease_token, or { status: empty }
POST /v1/missions/:id/heartbeat|complete|fail   { lease_token, ... }
POST /v1/missions                      { assignee, title, brief, payload, priority, realm }  (a person)
```

## Todos

hob owns one normalized todo contract; where the todos actually live is a
*backend*, and backends are rows, not code. The first kind is `omnifocus`,
which talks to [tally](TODOS.md#tally-and-omnifocus), an HTTP wrapper
around the OmniFocus app on the Mac mini. A backend has a realm, and RLS
hides it from any request below that clearance, so a household agent
cannot see a `personal` list. To share one folder of OmniFocus with
household agents, register a second backend on the same tally with a key
tally has *scoped* to that folder, at realm `household`.

```sh
export TALLY_KEY=... TALLY_HOUSEHOLD_KEY=...                # tally's bearer keys, in hob's environment
bin/rails "hob:todos:backend[jenner-omnifocus,omnifocus,http://mini.tailnet.ts.net:8377,personal]" KEY_ENV=TALLY_KEY PRIMARY=1
bin/rails "hob:todos:backend[house-omnifocus,omnifocus,http://mini.tailnet.ts.net:8377,household]" KEY_ENV=TALLY_HOUSEHOLD_KEY
bin/rails hob:todos:backends                                # what is registered, and whether each answers
bin/rails "hob:todos:check[house-omnifocus]"
bin/rails "hob:sentinel:policy[muse,todo.*,review]"         # agents reach todos through the sentinel: todo.list, todo.create, ...
```

`OWNER=` (default jenner), `ADDR=` (pin the connection to the mini's
tailnet address), `KEY=` (store the key in the row instead of naming an
env var), and `ENABLED=0` are the other knobs. A backend's key is never
shown again: responses say `key: "set"` or name the env var.
[TODOS.md](TODOS.md) is the design.

## The budget

The same idea, for money ([BUDGET.md](BUDGET.md)): one normalized contract
for accounts, categories, and transactions, and a *backend* row for where
the books are kept. The first kind is `ynab`. Amounts are decimals in the
budget's currency, negative for money out; tags are the #hashtags in a
memo; what an agent enters arrives unapproved, so it waits in YNAB for its
owner. A backend's realm decides who can see any of it: Muse is a
household agent, so the budget she helps with is a `household` backend.

```sh
export YNAB_TOKEN=...                                       # a YNAB personal access token, in hob's environment
bin/rails hob:budget:plans KEY_ENV=YNAB_TOKEN               # the plans it sees, with their ids
bin/rails "hob:budget:backend[house-ynab,ynab,<plan id>,household]" KEY_ENV=YNAB_TOKEN TIME_ZONE=America/Los_Angeles
bin/rails "hob:budget:check[house-ynab]"
bin/rails "hob:sentinel:policy[muse,budget.transactions,allow]"   # and the rest: BUDGET.md has the set
```

## Calendars

The same idea again, read-only for now ([CALENDARS.md](CALENDARS.md)): one
normalized contract for calendars and events, and a *backend* row for
where each calendar is kept. The kinds are `ics` (a subscription URL) and
`fastmail` (CalDAV, with an app password); `caldav` takes any other
server's calendar home. A repeating event comes back as one event per
occurrence, and times keep their zone. A row can be confined to some of an
account's calendars (`CALENDARS=`) or to free/busy (`VISIBILITY=free_busy`),
which is how part of a personal account is shared with household agents.

```sh
export FASTMAIL_APP_PASSWORD=...                           # a Fastmail app password with CalDAV access
bin/rails "hob:calendar:backend[jenner-fastmail,fastmail,personal]" USERNAME=you@fastmail.com KEY_ENV=FASTMAIL_APP_PASSWORD
bin/rails "hob:calendar:check[jenner-fastmail]"            # the calendars it sees
bin/rails "hob:calendar:backend[kids-ics,ics,household]" URL_ENV=KIDS_ICS_URL
bin/rails "hob:sentinel:policy[muse,calendar.*,allow]"     # calendar.calendars, calendar.events
```

## Mail

And again for mail ([MAIL.md](MAIL.md)), reading and writing: one
normalized contract for mailboxes and messages, and a *backend* row per
account. The kind is `fastmail` (JMAP, with an API token); `jmap` takes
any other JMAP server. Agents can search the inbox and archive, read a
message, poll for what arrived since a cursor they keep, make mailboxes,
and file messages (move, or label); they can send and reply only with a
person's approval, every time. A row can be confined to some mailboxes
(`MAILBOXES=`) or made `READ_ONLY=1`, which is how part of a personal
account is shared with household agents.

```sh
export FASTMAIL_API_TOKEN=...                              # a Fastmail API token: Email, plus Email submission to send
bin/rails "hob:mail:backend[jenner-fastmail,fastmail,personal]" KEY_ENV=FASTMAIL_API_TOKEN
bin/rails "hob:mail:check[jenner-fastmail]"                # whether it can send, and its mailboxes
bin/rails "hob:mail:backend[house-mail,fastmail,household]" KEY_ENV=FASTMAIL_API_TOKEN MAILBOXES=Household
bin/rails "hob:sentinel:policy[skipsy,mail.*,allow]"       # mail.send and mail.reply still wait for a person
```

## Texts

The household's text messages ([TEXTS.md](TEXTS.md)) come from the
Messages app on the Mac mini, by way of [herald](TEXTS.md#herald-and-messages),
an HTTP wrapper that reads the app's database and sends by asking the app
to, the way tally wraps OmniFocus and gofer wraps Chrome. One contract for
chats and messages (iMessage, SMS, and RCS alike), and a *backend* row per
herald key. Agents can list chats, read a conversation or search across
them, and poll for what arrived since a cursor they keep; they can send
only with a person's approval, every time. To share one family group chat
with household agents, register a second row on the same herald with a key
herald has *scoped* to that chat, at realm `household`.

```sh
export HERALD_KEY=... HERALD_FAMILY_KEY=...                # herald's bearer keys, in hob's environment
bin/rails "hob:texts:backend[jenner-messages,herald,http://mini.tailnet.ts.net:8379,personal]" KEY_ENV=HERALD_KEY ADDR=100.x.y.z
bin/rails "hob:texts:backend[family-texts,herald,http://mini.tailnet.ts.net:8379,household]" KEY_ENV=HERALD_FAMILY_KEY
bin/rails hob:texts:backends                               # what is registered, and whether each answers
bin/rails "hob:texts:check[family-texts]"                  # herald's status: the database, Contacts, the key's scope
bin/rails "hob:sentinel:policy[muse,text.*,allow]"         # text.send still waits for a person
```

`OWNER=`, `KEY=`, `READ_ONLY=1`, and `ENABLED=0` are the other knobs.

## People

Who the household knows ([PEOPLE.md](PEOPLE.md)): people and the handles
that reach them, the groups they are in, an append-only log of what passed
between them and the household, notes with bylines, and the **open loops**
derived from that log: the reach-out not answered, the reply owed, the
answer awaited. hob keeps this one itself. Every text backend's stream is
read on hob's clock (`PeopleSyncJob`, every 10 minutes), so an incoming 1:1
text opens a loop and the reply, sent from anywhere, closes it. Agents
read the brief on a person before they answer them; merging two records,
adding a handle to someone known, and dismissing a loop wait for a person.

```sh
bin/rails "hob:people:seed[jenner-messages]"              # a person per chat participant, a group per group chat
bin/rails hob:people:sync                                 # what the job does; the first run only notes where the stream is
bin/rails "hob:people:backfill[jenner-messages,2026-09-01]"   # read back over what came before
bin/rails hob:people:loops OLDER_THAN=7                   # what has waited a week
bin/rails "hob:people:realm[+15550001111,household]"      # let household agents know someone exists
bin/rails "hob:sentinel:policy[muse,people.*,allow]"      # merges, handles, and dismissals still wait for a person
```

## Notes

The household's notes ([NOTES.md](NOTES.md)) come from the Notes app on
the Mac mini, by way of [quire](NOTES.md#quire-and-notes), an HTTP wrapper
that asks the app itself, through its scripting interface, for everything
it reads and writes, the way tally wraps OmniFocus. One contract for
folders and notes, and a *backend* row per quire key. Agents can list
folders, search notes by folder, words, hashtag, or when they changed,
read one in full, and create, append to, or update one; there is no
delete. Writes stay in the household, so a policy decides them, as with
todos; allow `note.append` without `note.update` to let an agent add to a
list but never rewrite it. To share one Household folder with household
agents, register a second row on the same quire with a key quire has
*scoped* to that folder, at realm `household`.

```sh
export QUIRE_KEY=... QUIRE_HOUSEHOLD_KEY=...               # quire's bearer keys, in hob's environment
bin/rails "hob:notes:backend[jenner-notes,quire,http://mini.tailnet.ts.net:8380,personal]" KEY_ENV=QUIRE_KEY ADDR=100.90.105.100
bin/rails "hob:notes:backend[house-notes,quire,http://mini.tailnet.ts.net:8380,household]" KEY_ENV=QUIRE_HOUSEHOLD_KEY ADDR=100.90.105.100
bin/rails hob:notes:backends                               # what is registered, and whether each answers
bin/rails "hob:notes:check[house-notes]"                   # quire's status: Notes, the counts, the key's scope
bin/rails "hob:sentinel:policy[muse,note.*,allow]"
```

`OWNER=`, `KEY=`, `READ_ONLY=1`, and `ENABLED=0` are the other knobs.

## Meals: mise

The kitchen is a surface of its own, [mise](https://github.com/jenrzzz/mise),
and it hosts its capabilities itself: recipes, the week's meal plan, the
shopping list, each member's cravings and aversions, and a word with Chef
Saffron and Maggie. hob registers them from mise's manifest as webhook
capabilities and signs every delivery with a secret it hands to mise's
Coolify app; mise's `docs/HOB.md` is the contract, and SENTINEL.md
(*Capabilities*) is how registration works.

```sh
bin/rails "hob:surface:register[mise,https://mise.example.com]" APP=<mise's coolify app uuid>
bin/rails "hob:surface:capabilities[mise]"                       # what is registered, and how much each has been asked
bin/rails "hob:surface:refresh[mise]"                            # after mise ships a manifest change: no restart; new ones wait for
bin/rails hob:capabilities:unaccepted                            #   you to accept them (hob:capabilities:accept[name])

for cap in recipes recipe.get plan shopping_list preferences; do     # the reads: allowed outright
  bin/rails "hob:sentinel:policy[marley,mise.$cap,allow]" LIMITS='{"per_hour":60}'
done
for cap in recipe.add plan.add plan.remove shopping_list.add shopping_list.check preference.record preference.drop; do
  bin/rails "hob:sentinel:policy[marley,mise.$cap,review]" LIMITS='{"per_day":60}' \
    GUIDANCE="Marley keeps the kitchen for Tessa. Planning, listing, and recording what the family said they want are fine. Question a preference nobody said out loud, and anything that empties a day already planned."
done
bin/rails "hob:sentinel:policy[marley,mise.shopping_list.generate,confirm]"   # rebuilds the week's list from scratch
bin/rails "hob:sentinel:policy[marley,mise.chefs.ask,allow]" LIMITS='{"per_day":40}' \
  CONSTRAINTS='{"act":{"pattern":"^(false)?$"}}'                               # the chefs advise; they do not act on an agent's say-so
```

The `act` constraint reads: absent or `false`. With it, an agent can ask
the chefs anything but cannot have them change the plan or the list; a
person, through Claude Code, can (`mise_chefs_ask` with `act: true`).
The same capabilities are tools in Claude Code the moment they are
registered ([CLAUDE_CODE.md](CLAUDE_CODE.md)).

## Keeping watch: the ward

The ward ([WARD.md](WARD.md)) is where hob keeps the household's security
posture: infra's `security/audit.py` runs weekly on agentbox and posts its
report; hob turns the lines into findings that persist across runs (one
finding per drift, not one alarm per week), resolves what a *complete* run
no longer reports, notices when the scanner itself has gone quiet, and has
a model (role `ward-triage`) tell you what changed and what to do, on the
same ntfy topic and phones as the sentinel. A person acknowledges a
finding with a note and an expiry; that is the reviewed-decision line of
`SECURITY.md` with a clock on it.

```sh
bin/rails "hob:ward:setup[ward]"                    # the worker's key, shown once; registers the exposure check
bin/rails hob:ward:status                           # checks, open and acknowledged findings, the latest triage
bin/rails "hob:ward:ack[<id>]" NOTE='reviewed: intentional' UNTIL=2026-12-01
bin/rails "hob:ward:note[cadance]" BODY='8888 is a proxy; auth required on it'
bin/rails hob:ward:sweep                            # by hand; WardSweepJob runs it hourly (hob-jobs)
bin/rails "hob:sentinel:policy[butler,ward.status,allow]"   # let an agent ask how the house stands
```

```
POST /v1/ward/runs                     { check, exit_code, lines | output, started_at, finished_at, mission }   (the worker)
GET  /v1/ward/status · GET /v1/ward/findings?state=open|acknowledged|resolved|all · GET /v1/ward/runs
POST /v1/ward/findings/:id/ack         { note, until }  · POST …/unack
GET/POST /v1/ward/notes                { subject, body }                                                  (a person)
```

**Threats** ([THREATS.md](THREATS.md)) are what the ward is *told*: a CVE
with an exploit in the wild, an advisory, someone threatening the house.
A threat is matched against the inventory ward pulls from Coolify with
its own read-only token, defended on its own at Tier 0 (re-scan, a raised
scan cadence, an upstream watch) and Tier 1 (a task, a ping, a word to
the household's agents), and anything disruptive is only ever proposed
for a person to confirm. It resolves when ward can point at evidence: two
fresh checks an hour apart showing every matched asset at the fixed
version, or an actor window that passed quietly and a person agreed.

```sh
bin/rails hob:ward:inventory:sync                   # Coolify's resources and versions (HOB_WARD_COOLIFY_TOKEN, read-only)
bin/rails hob:ward:threat:report KIND=cve CVES=CVE-2026-109618 COMPONENT=php FIXED='8.3=8.3.36,8.4=8.4.27'
bin/rails hob:ward:threat:list                      # open threats; :show[<id>] for one with its history
bin/rails "hob:ward:threat:await[<id>]" SOURCE=github REPOSITORY=coollabsio/coolify CURRENT=4.0.0-beta.420
bin/rails "hob:ward:threat:decide[<id>,<proposal>,confirm]"
bin/rails "hob:sentinel:policy[skipsy,ward.threat.report,review]"   # agent reports are read by the reviewer first
```

## Claude Code

hob is an MCP server for a person's own assistant: `POST /v1/mcp` serves the
native capabilities visible at the connection's clearance as tools, plus the
few things only a person may do (`todo_delete`, `ward_findings`, `ward_ack`).
A person's key only, run directly as that person; `X-Hob-Clearance` caps it,
and here a cap that names no realm is refused. This repository is its own
plugin marketplace:

```sh
bin/rails "hob:key[jenner,claude-code]"     # a person's key for the plugin, shown once
```

```
/plugin marketplace add jenrzzz/hob
/plugin install hob@hob                     # asks for hob's URL, the key, and a clearance cap (personal)
```

The plugin (`plugins/hob`) carries no tool list, only skills: `hob:todos`,
`hob:capture`, `hob:ward`, `hob:artifacts`, and `hob:artifact`. See [CLAUDE_CODE.md](CLAUDE_CODE.md).
## Browsing

hob lends out the household's own browser a tab at a time: a *browser* is
a row naming a real, headed Chrome somewhere in the house, run by
[gofer](BROWSE.md#gofer) on the Mac mini with a profile a person has
logged into. An agent opens a *session* for a stated goal, gets the page
back as an accessibility snapshot with a ref on every element, and acts by
ref; gofer's key keeps the tab on the site and off checkout. A browser
has a realm (the profile's logins are somebody's), and RLS hides it below
that clearance.

```sh
export GOFER_KEY=...                                        # gofer's bearer key, in hob's environment
bin/rails "hob:browse:browser[mini-chrome,gofer,http://mini.tailnet.ts.net:8378,personal]" KEY_ENV=GOFER_KEY ADDR=100.x.y.z
bin/rails hob:browse:browsers                               # registered, and whether each answers
bin/rails hob:browse:sessions                               # open tabs, whose, and for what
bin/rails "hob:sentinel:policy[muse,browse.open,review]" GUIDANCE="..."   # the goal is judged once, at open
bin/rails "hob:sentinel:policy[muse,browse.*,allow]"        # steps ride on the session: browse.act, browse.snapshot, browse.close
```

`OWNER=`, `KEY=`, `DOMAINS=amazon.com,ynab.com` (narrower than gofer's
key), and `ENABLED=0` are the other knobs. [BROWSE.md](BROWSE.md) is the
design.

## The web

For a link that only needs following, not a browser (a newsletter's
List-Unsubscribe URL, say), an agent asks for `http.get` or `http.post`
and hob makes the one request, so the agent's own platform does not ask a
person to approve each connection. The rule decides whether a request
goes; hob decides where it can: only http and https on ports 80 and 443,
only to addresses on the public internet, never the tailnet, the LAN, or
the box itself, checked again on every redirect.

```sh
bin/rails "hob:sentinel:policy[muse,http.*,review]" \
  GUIDANCE="Muse may follow List-Unsubscribe links from the household's mail for lists Tessa asked to leave. Deny anything else."
```

`HOB_HTTP_DENY=example.com,203.0.113.7` keeps hob off the household's own
public names and addresses as well (domains, addresses, or CIDR ranges).
[HTTP.md](HTTP.md) is the design.

## API sketch

```
POST /v1/completions                   { role, operation, system | persona, messages,
                                         schema, tools, tool_choice, max_iterations,
                                         params, metadata, ref, realm, situation? }
                                       → { id, status: success|refused|tool_calls, content,
                                           parsed, tool_calls, usage, model, provider,
                                           snapshot, node }
                                       Accept: text/event-stream → delta… retry? tool_call… usage done
                                       { id, tool_results: [{ id, content }] }   # resume after tool calls
GET  /v1/completions/:id               a pipeline conversation's single turn (+ pending tool_calls)
POST /v1/conversations                 { title, realm }
GET  /v1/conversations?kind=chat|pipeline|all
GET  /v1/conversations/:id?branch=main
POST /v1/conversations/:id/chat        { content?, branch, persona | personas[], context,
                                         instruction, role, preset, situation, regenerate_at,
                                         tools, tool_choice, tool_results, max_iterations, memory }
                                       Accept: text/event-stream → delta… native_call/native_result… tool_call… usage done
                                       content / tool_results[].content: a string or [{ type: text|image, ... }]
                                       no content: the assistant speaks at the branch head
                                       context: string | hash | [{ name, body, budget, volatile }]
                                       blocks past the preset's scenario budget (2,000 tokens by default) are left out,
                                       the later ones first; the result names them in context_left_out
GET  /v1/conversations/:id/pictures/:digest   a picture a tool of the persona's showed in it, as a clean JPEG (MELUZINA.md)
GET  /v1/situation                     the signed-in person's visible facets and topics
POST /v1/situation                     { observations: [{ kind, slot?, value, realm?, basis?, observed_at?, ttl?, ref? }] }
POST /v1/situation/end                 { kind, slot? }
GET  /v1/metrics?whose=&retired=       what the household counts and how it stands (METRICS.md)
POST /v1/metrics                       { name, title, unit, measure, better, … }   define or change one
POST /v1/metrics/points                { metric, points: [{ value, at, note?, source? }] }
GET  /v1/locations?from=&to=           where this key's person has been, to them alone (LOCATIONS.md)
POST /v1/locations                     { person, fixes: [{ at, latitude, longitude, accuracy, … }] }
DELETE /v1/locations?from=&to=         for good, after a fresh passkey
GET  /v1/daybook?from=&to=             this key's person's day, put together from it (DAYBOOK.md)
PATCH /v1/daybook                      { presence?, log?, lastfm?, steam?, hidden_apps? }: what of it to keep and tell, and accounts to link
DELETE /v1/daybook?from=&to=           for good, after a fresh passkey
POST /v1/daybook/spans                 { person, kind, from, to, spans }: motion, workouts, sleep
PATCH /v1/daybook/entries/:id          { entry: { label?, activity?, from?, to? } }; DELETE takes it out
PATCH /v1/daybook/places/:id           { place: { name?, home?, private?, radius? } }
POST /v1/computers                     a one-time code to pair a computer with (DAYBOOK.md); DELETE /v1/computers/:id removes one
POST /v1/computers/pair                { code, name, platform } → its token, good only for the next
POST /v1/computers/report              { from, to, spans, front }: which app was in front
POST /v1/computers/browsing            { browser, from, to, visits }: which sites were visited
POST /v1/conversations/:id/events      { content, branch, meta }   # role: event node
POST /v1/conversations/:id/branches    { name, at: <node hash> }   # fork = ref
GET  /v1/usage?ref=&role=&operation=&since=&surface=
GET  /v1/todos?backend=&status=open|done|dropped|all&actionable=&list=&tag[]=&flagged=&repeats=
              &due_before=&due_after=&start_before=&q=&updated_after=&sort=&limit=
                                       → { todos: [{ id: "<backend>:<id>", backend, title, notes, status,
                                           actionable, blocked, flagged, due_at, start_at, planned_at,
                                           completed_at, tags, list, parent_id, has_children,
                                           estimate_minutes, repeats, repeat: { rule, method } | null,
                                           url, created_at, updated_at }],
                                           unavailable: [{ backend, error }] }
GET  /v1/todos/:id
POST /v1/todos                         { title, notes, flagged, due_at, start_at, planned_at, estimate_minutes,
                                         tags, list, parent_id, repeat: { rule: RRULE, method: fixed|due|start },
                                         backend }                               unknown attributes are a 422
PATCH /v1/todos/:id                    the same, plus notes_append, add_tags, remove_tags; null clears a date or a repeat
POST /v1/todos/:id/complete|reopen|drop · DELETE /v1/todos/:id
GET  /v1/todo_lists?backend=&status=&q= → { lists: [{ id, backend, name, kind: project|inbox, path, status, open_count }], unavailable }
GET/POST/PATCH/DELETE /v1/todo_backends[/:name] · POST /v1/todo_backends/:name/check   (a person)
POST /v1/browse_sessions               { goal, url, browser, domains, ttl, screenshot, max_chars }
                                       → { session: { id, browser, goal, status, steps, url, title, domains, expires_at },
                                           snapshot, truncated, blocked, screenshot }
GET  /v1/browse_sessions[/:id?screenshot=1] · DELETE /v1/browse_sessions/:id
POST /v1/browse_sessions/:id/actions   { action: navigate|click|type|press|select|hover|scroll|back|forward|reload|wait|read, ... }
GET/POST/PATCH/DELETE /v1/browsers[/:name] · POST /v1/browsers/:name/check   (a person)
GET  /v1/personas · /v1/models · /v1/snapshots/:hash
POST /v1/memory/observations           { observations: [{ about, body, kind?, persona?, evidence?, observed_at? }] }
POST /v1/memory/recall                 { query?, about?, persona?, scope?, limit?, budget? }
GET  /v1/memory/file?persona=&about=   what a persona has noted about someone
GET  /v1/memory/entities · /observations/:id · POST …/supersede · …/retire
GET  /v1/personas/:key/sheet · POST …/sheet/revisions · …/revisions/:id/apply · …/sheet/rollback · …/sheet/accrete
```

Tools are client-session by default: `tools: [{ name, description, input_schema }]`
declares what the *caller* can run. With `memory:` on (MEMORY.md), hob also
offers a persona its own native `recall` and `remember`, runs them inside the
request, and hands back only the caller's calls. When the model calls one, hob appends a
`tool_call` node per call, answers with `status: tool_calls`, and ends the
request. The caller executes and posts `tool_results: [{ id, content }]` to
the same endpoint (with the completion's `id`, or the conversation's next
turn); hob appends `tool_result` nodes and asks the model again. Past
`max_iterations` rounds (default 10) since the last spoken user line, the
tools stay declared but the model may not call them, so it has to answer. A tool result's `content` may carry
images (`{ type: "image", media_type, data }` blocks) and `error: true`, which
reaches the model as a failed result.

A refusal is HTTP 200 with `status: refused` (the call happened and was
metered). Upstream rate limits and outages are 503 with `Retry-After` when
known. Every gateway attempt, including failures, is a `usage_events` row;
cost comes from `model_prices` (USD per million tokens, prefix-matched).
Beside each row whose call got a reply, a `usage_payloads` row keeps what the model
said (text, thinking, tool calls) at the call's realm; pass `realm:` to
`Gateway.complete` (ChatTurn and Completion pass the conversation's taint
realm), or it defaults to the clearance in force.

```
bin/rails test                         # Gateway::Fake stands in for providers
cd clients/ruby && rake test           # the Ruby client gem (clients/ruby, `gem "hob"`)
```

The Ruby client is the `hob` gem in [clients/ruby](clients/ruby/README.md):
`Hob::Client#complete` / `#chat` / `#conversations` / `#usage` / `#todos`,
with `Hob::Fake` for the apps' tests.

Auth is `Authorization: Bearer <key>`; `X-Hob-Clearance` can cap a request's
realm clearance downward (never up). Postgres RLS makes rows above the
request's clearance structurally invisible.
