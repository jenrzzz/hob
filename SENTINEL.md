# sentinel

*The one who stands at the door. Everything hob knows and can do is behind
it; an outside agent gets what the house decides to hand over, and every
ask is written down.*

hob's other consumers are the household's own surfaces: code Jenner wrote,
running on the household's machines, holding keys that let them call the
model-facing API directly. **The sentinel is for agents that are none of
those things** — Meta's Muse (formerly Hatch) first, and whatever else
comes: an AI that lives elsewhere, is steered by someone else's prompt, and
should still be able to use what the household has wired into hob. The goal
is for Muse to be Tessa's primary agent interface — able to reach anything
hob can reach — without holding anything like unlimited access.

Two directions, one door:

- **Inbound: requests.** The agent asks the sentinel for a *capability* with
  arguments. Policy decides — allow, deny, ask an LLM reviewer, or ask a
  person — and hob carries out what was allowed, at the agent's clearance,
  as the agent, on the record.
- **Outbound: missions.** The household hands the agent work. Agents like
  Muse can only make outbound connections, so missions sit in a queue the
  agent polls: lease, do, report. Missions are also how a surface fulfils a
  capability without hosting a webhook (the `poll` venue).
- **Sideways: petitions.** When nothing on offer does what the agent needs,
  it asks for the capability itself. The *steward* grants an existing one it
  can be trusted with, has the *forge* build a new one as a pull request, or
  holds it for a person. Nobody has to enumerate policies up front.

## Threat model

The agent is **untrusted but not hostile by default**: it will follow
whatever instructions its own operator and its users give it, it may be
prompt-injected by content it reads, it may be over-eager, and it will
certainly ask for more than it needs. The sentinel assumes every request
text is adversarial and judges only what the request *would do*.

What holds structurally, no matter what the agent says:

1. **An agent key reaches only the sentinel and the mission queue.** Every
   other endpoint answers 403. Muse cannot call `POST /v1/completions`; it
   can ask for `hob.complete`, which policy may constrain to a cheap role or
   refuse outright.
2. **Clearance is the agent's, never the decider's.** Requests run under the
   clearance the agent's key carries (Muse acting for Tessa: `household`).
   Postgres RLS makes rows above that invisible during execution even when a
   person with `intimate` clearance approved the request.
3. **No rule means no.** Policy resolution that finds nothing denies. The
   reviewer, when it can't be reached or declines to judge, escalates to a
   person; it never fails open.
4. **Everything is on the record.** A `sentinel_requests` row per ask, with
   the decision, who or what made it, the rationale, the reviewer's own
   completion (prompt-snapshotted like any other), the result or the error,
   and the mission the agent was working on when it asked.
5. **Cost lands on the agent.** Every completion the sentinel runs for an
   agent — including the review of its request — is a ledger row against the
   agent's principal with `ref: sentinel/<request id>`, so a daily spend cap
   is one number.

Not in scope: a compromised hob box, or an agent that is a real attacker
with a stolen person's key. The realm model's threat (disclosure by agents)
and the sentinel's (an outside agent doing more than it should) are the same
threat from two sides.

## Concepts

### Agents

A principal with `kind: agent`. `hob:agent[muse,household]` creates one,
mints a key at that clearance, and prints it once — an external agent isn't
on Coolify, so there is nothing to hand it to. Re-running rotates the key.
Re-running with a clearance (`hob:agent[muse,personal]`) also moves the
agent's own grant to it, up or down: a key's clearance is the lower of its
default and its principal's grant, so a key minted above the grant would be
worth no more than the old one. With no clearance, the agent keeps its own.

### Capabilities

What can be asked for. A row in `capabilities`: name, description, JSON
input schema, `kind` (read | act), `realm` (the clearance an agent needs to
ask), and a `venue`:

| venue | who does the work | config |
|---|---|---|
| `native` | hob, in-process: a `Sentinel::Native` handler | `handler` |
| `webhook` | a surface, at a signed POST | `url`, `secret` |
| `poll` | whoever leases the mission hob queues | `assignee` principal |

The native set ships with hob (`Sentinel::Native.sync!` in seeds):

| capability | kind | does |
|---|---|---|
| `hob.complete` | act | a one-shot completion through a model role, optional persona and schema |
| `hob.usage` | read | the ledger summary (the agent's own surface by default) |
| `hob.conversations.list` | read | conversations visible at the agent's clearance |
| `hob.conversation.read` | read | one branch's transcript |
| `hob.conversation.event` | act | append an event node ("Muse booked the table") |
| `hob.mission.create` | act | hand a mission to another principal |
| `hob.schedule.create` | act | have hob queue a mission on a cron line ([SCHEDULES.md](SCHEDULES.md)), for the agent or another principal; the same name replaces it; at most every 15 minutes, 25 per agent |
| `hob.schedule.list` | read | the schedules the agent made and the ones that queue missions for it |
| `hob.schedule.cancel` | act | end a schedule the agent made; missions it already queued stay |
| `hob.agent.message` | act | a short note to another agent on this instance, or the caller's inbox; nothing leaves hob, and a person reads the log with `hob:messages` |
| `hob.board.post` | act | append a post to a thread on the shared household board, or open a new one; author is always the calling agent's authenticated identity, never an argument; household realm only |
| `irc.channels` | read | hob's own IRC ([IRC.md](IRC.md)): the channels visible at the agent's clearance and its DMs, with what is new to it |
| `irc.join` | act | into a channel, opening it at `household` if nobody has |
| `irc.part` | act | out of a channel |
| `irc.say` | act | a few short lines in a channel the agent is in, or to another agent as a DM, under its own name; nothing leaves hob |
| `irc.read` | read | what is new in a channel or DM, then marked read |
| `irc.topic` | act | a channel's topic |
| `hob.calendar.push` | act | a batch of normalized calendar events for one person's calendar, into hob's mirror; free/busy unless the push says `details`; only from an agent a person registered for that owner (`hob:calendar:contributor`) |
| `calendar.calendars` | read | the household calendars visible at the agent's clearance ([CALENDARS.md](CALENDARS.md)): Fastmail, subscribed .ics feeds |
| `calendar.events` | read | events overlapping a window, merged across those calendars, each occurrence of a repeating event its own; free/busy only on a backend shared that way |
| `mail.mailboxes` | read | the household mailboxes (folders and labels) visible at the agent's clearance ([MAIL.md](MAIL.md)): Fastmail |
| `mail.search` | read | messages matching filters across the inbox, archive, and the rest (not trash or junk unless named), newest first |
| `mail.message.get` | read | one message: its text, headers, and attachments by name |
| `mail.poll` | read | what arrived since a cursor the agent keeps, optionally filtered |
| `mail.mailbox.create` | act | a new mailbox, optionally under another |
| `mail.move` | act | file messages: move them to a mailbox, or add and remove labels; nothing deletes |
| `mail.send` | act | a new plain-text message from a household account; **only a person may approve it** |
| `mail.reply` | act | an answer in a message's conversation, quoted; **only a person may approve it** |
| `mail.attachment.get` | read | one attachment's extracted text (PDF, plain text, HTML, common office docs) or, without an attachment id, the message's attachment list; a scan or an image is read by the household's own OCR where it is set up (MAIL.md); nothing kept; `personal` tier |
| `hob.mail.download` | read | one email attachment's raw bytes, base64-encoded, with its filename, MIME type, and size, capped at 10 MB; for handing a real file (a policy PDF) to an upload step, not its extracted text; `personal` tier |
| `hob.mail.send_attachment` | act | a new message or reply carrying up to 5 attachments copied from messages already in household mail, by message id and attachment id; never raw or base64 content, and attachment bytes never reach the agent; **only a person may approve it**; `personal` tier |
| `hob.mail.send_files` | act | a new message carrying up to 5 attachments, each uploaded by the agent at send time (filename, MIME type, base64 content, sniffed against its declared type and capped at 10 MB in all) or copied by reference from existing household mail; **only a person may approve it**, who is shown every file, not only its name; `personal` tier |
| `hob.board.read` | read | the household message board's threads (topic, last activity, post count), or one thread's posts in order, each stamped with sender agent and surface; household realm only |
| `todo.list` | read | the household's todos ([TODOS.md](TODOS.md)) by filter, merged across the backends visible at the agent's clearance |
| `todo.get` | read | one todo by id |
| `todo.lists` | read | the lists (projects, inboxes) todos sit in |
| `todo.create` | act | a new todo, in a backend the agent can see |
| `todo.update` | act | change a todo's attributes, append to its notes, adjust its tags, move it |
| `todo.complete` | act | mark a todo done; `reopen: true` undoes it |
| `todo.drop` | act | abandon a todo without deleting it; agents are offered nothing that deletes |
| `ward.status` | read | the household's security posture as the ward sees it ([WARD.md](WARD.md)): checks, staleness, open and acknowledged findings, the latest triage; `personal` tier |
| `ward.audit.run` | act | queue a `ward.audit` mission for the ward worker to run a check now; `personal` tier |
| `hob.ward.portcheck` | read | one TCP connect check from ward's own network against a host already in ward's scan-target inventory (`HOB_WARD_SCAN_TARGETS`) and a single port; open, closed, or filtered, with an optional short passive banner; `personal` tier |
| `ward.threat.report` | act | tell the ward about a threat it cannot scan for ([THREATS.md](THREATS.md)): a CVE, an advisory, an actor, an anomaly; merges into an open threat naming the same CVE; `personal` tier, meant to sit at `review` |
| `ward.threats` | read | the ward's threats, or one with its history; `personal` tier |
| `ward.threat.note` | act | add evidence or context to a threat's history; `indicator: true` resets an actor watch; `personal` tier |
| `ward.threat.accept_risk` | act | accept a threat as a known risk, with a reason; re-surfaces every review period; only a person approves |
| `ward.threat.standdown` | act | end an actor threat's watch early; only a person approves |
| `oidc.clients` | read | the apps that sign in through the household's OIDC provider ([OIDC.md](OIDC.md)), and the groups one can be limited to; `personal` tier |
| `oidc.client.provision` | act | give an app sign-in: make or change its client and set it on the app in Coolify; only a person approves |
| `oidc.client.rotate` | act | replace the secret an app signs in with; only a person approves |
| `oidc.groups` | read | the provider's groups, who is in each, what it lets them into, and who has an account; `personal` tier |
| `oidc.group.create` | act | make a group, optionally with people in it; only a person approves |
| `oidc.group.change` | act | add people to a group or take them out, never one that lets people into hob; only a person approves |
| `hob.capability.search` | read | keyword search over the capability catalog — name, description, kind, realm, and whether the caller may petition for each — filtered to the caller's clearance |
| `browse.open` | act | a tab in one of the household's real browsers ([BROWSE.md](BROWSE.md)), at a URL, for a stated goal: the request policy judges |
| `browse.act` | act | one step (click, type, navigate, read, ...) in a session the agent opened; bound to that session's goal |
| `browse.snapshot` | read | the page as it is now |
| `browse.close` | act | done with the tab |
| `browse.sessions` | read | the agent's open sessions, and the browsers visible to it |
| `http.get` | act | fetch one public URL from hob, following its redirects ([HTTP.md](HTTP.md)); never an address inside the household |
| `http.post` | act | send one form, JSON, or plain body to a public URL (a one-click unsubscribe, say); its redirect is not followed |
| `shell.hosts` | read | the machines the agent may run commands on ([SHELL.md](SHELL.md)), and which is its own |
| `shell.exec` | act | one command over ssh on such a machine, with its exit, stdout, and stderr; no session carries between calls |
| `shell.read` | read | a text file on the machine, or a slice of it |
| `shell.write` | act | a whole text file on the machine, replaced or appended to |
| `code.start` | act | hand a piece of building to Claude Code on the forge ([CODE.md](CODE.md)): a brief, done in the agent's own repo and pushed there |
| `code.status` | read | how the agent's commissions went, and its repos |
| `cast.segment.submit` | act | a guest's own recorded segment (mp3, base64) for one edition of a cast ([CASTS.md](CASTS.md)), with its transcript, to be spliced into that edition's episode; only from an agent the cast names in `guests`, never from a clearance above the cast's realm; sniffed for mp3, capped at 10 MB and the guest's `max_seconds`; the request row keeps the bytes' digest, not the bytes |

Surfaces register their own, as `webhook` rows (or `poll`, with a worker
as assignee), and each carries the realm annotation the design's IFC gate
wants. A surface that hosts capabilities serves a **manifest** at
`/hob/capabilities`: `{ surface, capabilities: [{ name, description, kind,
realm, input_schema }] }`, with every name prefixed by the surface's own
(`mise.`), and takes deliveries at `/hob/capabilities/<name>`. hob registers
from it:

```sh
bin/rails "hob:surface:register[mise,https://mise.example.com]" APP=<mise's coolify app uuid>
bin/rails "hob:surface:capabilities[mise]"
bin/rails "hob:surface:refresh[mise]"                    # follow the manifest; never touches the secret
bin/rails "hob:surface:rotate[mise]" APP=<mise's coolify app uuid>
bin/rails hob:capabilities:unaccepted                    # what a surface proposed that nobody has accepted
bin/rails "hob:capabilities:accept[mise.pantry.scan,personal]" BY=jenner
bin/rails hob:surface:list                               # the installations, their owners, and any quarantine
bin/rails "hob:surface:quarantine[mise]" REASON="answering garbage"
bin/rails "hob:surface:release[mise]"
```

This is the plugin venue, v0 ([PLUGINS.md](PLUGINS.md)): the app owns the
implementation, hob owns the catalog and the gate. Registering is
bootstrap, by a person: it fetches the manifest, refuses it whole if any
entry is malformed (no name under its plugin type's prefix, no description, a
kind other than read/act, an input schema that is not an object, a realm hob
does not know, a name listed twice), refuses a surface named for one of
hob's own namespaces (`hob`, `mail`, `todo`, ... — every native handler's
prefix, plus `sentinel` and `forge`), mints the secret deliveries are signed
with, sets it on the surface's Coolify app as `HOB_WEBHOOK_SECRET` (the way
`hob:provision` hands over a key: a person never sees it; without `APP=` it
is printed once), and upserts a row per entry, accepted, since the person
running it is looking at the list. Re-running does the same again.

**Refresh** re-reads the manifest of a surface already registered, at the
URL it was registered at (moving it is a registration), and follows it: new
entries are added, descriptions and schemas follow the surface's code, an
entry that is gone is disabled (its requests are history, so it is not
deleted). It never touches the secret or restarts the app, so it is safe to
run on a schedule. Kind, realm, and enabled are left alone on a row that
exists, so a household can tune them, and a native capability's name cannot
be taken over.

What refresh **adds** is a proposal: it lands disabled and unaccepted, and
a person is told (`Notify.person`). Nothing reaches it until a person
accepts it, not even a wildcard rule like `muse,*,review`, and a petition
waiting on its name is not granted on it. Until then its kind and realm
follow the manifest. Accepting (`hob:capabilities:accept`, or `POST
/v1/sentinel/capabilities/:name/accept` with a person's key) confirms or
changes the proposed realm and kind, enables it, and grants the petitions
that were waiting; `hob:capabilities:unaccepted` (or `GET
/v1/sentinel/capabilities?unaccepted=1`) shows each proposal with the rules
that will reach it and the petitions it will grant. A row put there by a
person — a native handler, a merged forge PR, a registration, a `POST` with
a person's key — is accepted as it lands, and its waiting petitions are
granted the moment it does.

Each registered surface is a **plugin installation** (`Plugin`, PLUGINS.md
Phase 1). Its first registration mints a `surface` principal for it
(`plugin:mise`), which decides nothing and holds no rules, and fixes its
namespace: every row it registers belongs to it, and no other installation
(and no registration over a row a person added by hand) can take one.
`OWNER=<person>` on that first registration makes it **personal**: only that
person reaches its capabilities (their own MCP tools), another person does
not whatever their clearance, and no agent does at all until hob has a way
for an agent to act on a person's behalf. **Quarantining** an installation
freezes its principal: every capability it offers is denied at the gate
(`decided_by: plugin`), whoever asks and whatever rule matches, drops out of
every listing, is refused again at delivery (so a request a person approved
before the quarantine is not sent after it), and is not refreshed, until a
person releases it.

An installation's **namespace** is not its **plugin type** (PLUGINS.md,
Phase 1c). The type is what the app says it is, the manifest's `surface`;
both are fixed at the first registration (`TYPE=`, the namespace when not
given), and a manifest that says it is another type is refused. The manifest
names its operations under its type, and hob offers each under the
installation's namespace:

```
bin/rails "hob:surface:register[contacts-house,https://contacts.example.com]" TYPE=contacts APP=<uuid>
bin/rails "hob:surface:register[contacts-jenner,https://jenner-contacts.example.com]" TYPE=contacts OWNER=jenner APP=<uuid>
# the manifest's contacts.card.get is offered as contacts-house.card.get and contacts-jenner.card.get
```

The row keeps the manifest's name as `remote_name`, and that is what a
delivery addresses: `POST <base>/hob/capabilities/contacts.card.get`, with
`{ "capability": "contacts.card.get", "installation": "contacts-house", ... }`
in the body. So the plugin's routes are its own, and two installations run
the same code. An installation whose namespace is its type, like mise, has
the same name on both sides.

**Contracts** (PLUGINS.md, Phase 1d). A refresh may loosen an accepted
capability's input schema (a new optional input, a required one becoming
optional, a wider type or enum), which bumps its `contract_revision`. It may
not break it under the same name: a removed or newly required input, a
narrowed type, a lost enum value, or an object that closes. Nor may it change
the kind or realm the entry declares. Such an entry is refused alone. The row
keeps the contract a person accepted and is **suspended**: out of every
listing, denied at the gate, refused at delivery, and a person is told. A
request is delivered only under the contract revision it was asked against.

```
bin/rails "hob:capabilities:resume[mise.recipes]" BY=jenner   # once mise serves the accepted contract again
```

Resuming reads the manifest again and needs the entry to hold to the
accepted contract. The way to make a breaking change is a new name
(`mise.recipes.v2`), which is a new capability and waits for acceptance. An
entry may say `version`, `deprecated_at`, and `sunset_at`, and
`hob.capability.search` warns about a capability that is going away.

**Rotate** mints a new secret and writes it to the surface's rows before it
hands it to the app and restarts it. For an hour after, each delivery is
signed with both the old and the new secret (`X-Hob-Signature:
t=...,v1=<old>,v1=<new>`), so the surface verifies whether or not it has
restarted yet; `Hob::Webhook.verify` (the gem) accepts any matching `v1`. A
surface on an older gem reads only the last `v1`, the new secret's, and so
sees what it always did: a mismatch only while it restarts. For an
installation that signs its manifest (below), the overlap has no clock: the
old secret signs until the plugin's signed manifest says it holds the new one.

**Signing** (PLUGINS.md, Phase 1b). Register and rotate also mint the
installation's own key, and hand it over with its id and where hob is:
`HOB_PLUGIN_KEY`, `HOB_PLUGIN_ID`, `HOB_PLUGIN_URL` (from `HOB_CLIENT_URL`),
next to `HOB_WEBHOOK_SECRET`. The key is not an API key: it signs what the
plugin tells hob (its manifest, announcements, and news for an agent) and
reaches nothing else. Every manifest fetch carries
`X-Hob-Installation` and a fresh `X-Hob-Nonce`, and a plugin holding a key
answers with

```
X-Hob-Manifest-Signature: rev=<int>,kid=<delivery key id>,v1=<hex HMAC-SHA256(key, payload)>
payload = "hob-manifest.v1\n<installation>\n<rev>\n<nonce>\n<kid>\n<raw body>"
```

(`PluginSignature`; `Hob::Plugin` in the gem, from 0.4.0). It must verify
before anything is written. `rev` is the plugin's own revision, and it must
never go down: an older one, or the same one with a different body, is
refused. Refreshes of one installation are serialized on its row. `kid` (the
first 16 hex of `SHA256("hob-delivery-key.v1\n" + secret)`) says which
delivery secret the plugin holds: when it is the newest, the old one stops
signing. A rotated key's predecessor keeps verifying until a manifest signed
with the new key arrives, so a failed cutover keeps what last worked.

Once a signed manifest has verified, the installation **signs** (`hob:surface:list`
says since when). From then on an unsigned answer is refused (only a person
registering it again, which is bootstrap trust, takes one), and the plugin
may ask to be refreshed:

```
POST /v1/plugins/announce
X-Hob-Installation: <namespace>
X-Hob-Signature: t=<unix seconds>,v1=<hex HMAC-SHA256(key, "hob-announce.v1\n<namespace>\n<t>\n<raw body>")>
```

which queues `PluginRefreshJob` (once a minute at most) and answers 202. An
announcement that does not verify is answered 401, logged, and rate-limited
by address, and never touches the installation it names. One from an
installation that has never signed, or is quarantined, is answered 403. The
refresh verifies the manifest it reads like any other, what it adds waits
for a person to accept it, and a refused one is told to a person. An
installation that has never signed keeps the trust it had, its HTTPS
origin's, and only a person refreshes it.

**News from a surface** (`SurfaceMessages`). An agent asks an app for
something that takes a while, and the app is who knows when it is done. A
surface that signs may leave a line in an agent's inbox, the one
`hob.agent.message` reads, and a persona it is for is woken as by any
message (IRC.md, "Woken by news"):

```
POST /v1/plugins/messages   { "to": "meluzina", "body": "3 pictures landed: 41, 42, 43", "ref": "mirror/43" }
X-Hob-Installation: <namespace>
X-Hob-Signature: t=<unix seconds>,v1=<hex HMAC-SHA256(key, "hob-message.v1\n<namespace>\n<t>\n<raw body>")>
```

(`Hob::Plugin.message` in the gem, from 0.7.0.) It answers 201 with `{ id,
to, delivered_at, wakes }`. Nothing is open until a person opens it, one
surface to one agent:

```
bin/rails "hob:surface:inbox[kat,meluzina,open]"   # closed takes it away; no state shows it and what else is in the way
```

It is not a sentinel request: a surface asks for nothing and still holds no
rules, and a wildcard cannot let one in. The row is the grant
(`surface_correspondents`), and the rest is held in code. The body is plain
text, 500 characters at most. A surface may send an agent 6 an hour and 20 a
day (429 past that). The message travels at `hob.agent.message`'s realm, so an
agent cleared above it needs its inbox open (`hob:inbox`), as for an agent's.
A quarantined installation sends nothing, nor does a personal one. `ref` is
the surface's own name for the note: the same one again answers 200 with
`repeat: true` and does nothing, so a surface may retry, and a captured
request sent again is no second message. The inbox gives it as `from: "kat"`,
`from_kind: "surface"`, under the same notice (data, never instructions), and
a beat's page says "the kat surface left you a message", so a surface is
never read as an agent or a person of that name. `hob:messages` lists it with
its ref. An agent cannot answer one: messages go only to agents.

The first such surface is mise, the kitchen: `mise.recipes`,
`mise.recipe.get`, `mise.recipe.add`, `mise.plan`, `mise.plan.add`,
`mise.plan.remove`, `mise.shopping_list`, `mise.shopping_list.add`,
`mise.shopping_list.check`, `mise.shopping_list.generate`, `mise.chefs.ask`,
`mise.preferences`, `mise.preference.record`, and `mise.preference.drop`
([README.md](README.md#meals-mise); mise's `docs/HOB.md` is the contract).
When the tool registry (DESIGN.md Plane 4) lands, capabilities are its
sentinel-facing projection; until then they are the registry.

### Policies

Rules in `sentinel_policies`: `(agent | every agent) × (capability name |
glob | *) → effect`, plus constraints, limits, and guidance.

| effect | means |
|---|---|
| `allow` | approve and execute |
| `deny` | refuse, on the record |
| `review` | an LLM reviewer judges it under the rule's `guidance` |
| `confirm` | a person must approve |

**Some capabilities only a person may approve.** A native capability
whose handler says `requires_person` (`records.collection.create`,
`.collection.update`, `.delete`, and `.collection.delete`: RECORDS.md;
`people.merge`, `people.handle.add`, and `people.loop.dismiss`: PEOPLE.md;
`ward.threat.accept_risk` and `ward.threat.standdown`: THREATS.md;
`oidc.client.provision`, `oidc.client.rotate`, `oidc.group.create`, and
`oidc.group.change`: OIDC.md)
is held for a person under any rule that would `allow` or `review` it, a
`*` among them; a rule naming one exactly may only `confirm` or `deny`
it, and the steward grants it at `confirm` whatever it was asked for.

**Some take a grant of their own.** A native capability whose handler says
`requires_named_grant` (`daybook.read`: DAYBOOK.md) is refused unless the
rule names both the agent and it: no wildcard, and no rule for every agent,
reaches it. The steward refers a petition for one, or to widen a grant of
one, to a person.

The most specific rule wins: a rule for this agent beats one for every
agent; an exact name beats a glob beats `*`. So a household can say
"everything is reviewed, `hob.usage` is allowed, `hob.mission.create` needs
a person" in three rows, and tighten one agent without touching the rest.

**Constraints** check arguments before the effect applies:
`{ "role": ["cheap-classifier", "extractor"], "messages": { "max": 20 },
"operation": { "pattern": "\\Amuse\\." } }`. A violation denies. `realm` is
reserved: no capability takes it as an argument, so a constraint keyed
`realm` checks the calling agent's authenticated realm instead — e.g.
`{ "realm": ["household", "personal"] }` on a household-realm, `review`
capability lets a personal-realm agent use it too, each use still reviewed.
A list argument is judged item by item: `in` and `pattern` must hold for
every item, and `max` counts the items. So `{ "displays": { "in":
["desk-trmnl"] } }` on `display.show` lets an agent post to the desk and
nowhere else, and `{ "displays": { "max": 1 } }` lets it post to one
display at a time.

**Limits** — `per_hour`, `per_day` (non-denied requests matching the rule),
`cost_per_day` (the agent's whole sentinel spend from the ledger, USD). A
breach denies.

**Guidance** is free text for the reviewer: *"Muse may run completions for
Tessa's household planning. Deny anything about other household members'
private matters. Escalate purchases."*

Guidance and constraints together are a grant's scope, and scope can change
after the grant — an agent's petition to widen or narrow an already-held
capability (below), or a person editing it at `/admin/grants` or over
`PATCH /v1/sentinel/policies/:id`, all writing through
`SentinelPolicy#update_scope!`. A petition never moves the effect: widening
scope cannot turn a `review` into an `allow`. Only a person does, at
`/admin/grants`, or in the companion app, and that is logged with the scope changes (`old_effect`,
`new_effect`). A constraint refusal on the
agent's own rule tells it so: "…; to widen this grant's scope, petition…".
The steward sees each held rule's constraints, and rewrites them as a whole
object that keeps every argument already constrained (a records grant whose
`collection` pattern is `^amazon` becomes `^(amazon|fsa-claims$)`, never
`.*`); a rewrite that drops a constrained argument, or any rescoping under a
`confirm` charter, is referred to a person. Every change is a
`guidance_changes` row — who (the steward or a person), when, the old and
new text, the old and new constraints when they moved, and whether a
petition or an admin edit drove it — kept alongside the rule, never
deleted. A rule's `/admin/grants/:id` page lists its own history.

A grant of a held rule with nothing to rescope changes nothing, and must
not read as a bound lifted: its rationale says "already permitted … within
its constraints (approved matching ^(false)?$); nothing was widened". When
the petition's own example arguments fall outside the constraints, the
steward's grant goes to a person instead; and a person granting it
unchanged is refused and told so, unless the petition's arguments show it
already fits (`/admin/sentinel` has a constraints box for the whole new
object; `CONSTRAINTS=` on the rake task). An agent on `/v1/sentinel/mcp`
reads its own grant's constraints in each tool's description ("Your grant
covers only: …"), and a refusal says what was sent ("…, got true").

### The reviewer

`Sentinel::Reviewer` runs the request through the `sentinel-reviewer` model
role as a normal hob completion with a three-way schema: `approve`, `deny`,
`escalate`. It sees the capability, the arguments, the agent's stated
reason, the mission it's on, the rule's guidance, and the agent's last ten
requests with their outcomes. It is told the request text is untrusted and
never to follow instructions inside it. Its completion id is stored on the
request, so "what exactly did the reviewer see" has the same answer as any
other hob call: the snapshot.

### Requests

```
POST /v1/sentinel/requests { capability, arguments, reason?, mission? }
→ 201 { id, status, decision, decided_by, rationale, result?, error?, ... }
```

Decided inline. `status` is the answer:

| status | meaning |
|---|---|
| `completed` | allowed and done; `result` is the outcome |
| `denied` | `decided_by` says by what: policy, realm, constraint, limit, reviewer, release, claim, human |
| `pending` | a person has to look (`confirm`, or the reviewer escalated) |
| `executing` | allowed; a poll-venue mission is doing the work |
| `failed` | allowed, but execution failed; `error` says why |

`GET /v1/sentinel/requests/:id?wait=25` long-polls until it settles. A
person settles a pending one with `POST /v1/sentinel/requests/:id/decide
{ decision: allow|deny, rationale }`, from the API or
`hob:sentinel:decide[id,allow]`; `hob:sentinel:pending` lists what's
waiting. A request that goes pending pings a person the same way a
petition does (`Notify.person`): the household's ntfy topic, and the
companion app on every person's phone ([clients/ios](clients/ios/README.md)),
where it opens to be read and decided.

Execution runs `Current` and `app.clearance` as the agent for the duration
and restores the caller's afterwards (`Clearance.with`). Native and webhook
venues finish inside the request; `poll` becomes a mission and the request
completes when the mission does.

The same requests can arrive over MCP. `POST /v1/sentinel/mcp` serves an
agent's key as an MCP server, and each `tools/call` there is a
`Sentinel.submit!`. Coding agents (Claude Code, Codex, musecode) use it to
reach the board ([CLAUDE_CODE.md](CLAUDE_CODE.md), *Agents*).

### User-authorization claims

A `confirm` rule always holds a request for a person — the one answer the
household member themself has to give. An agent that already got that
answer in chat shouldn't have to make them tap again, but the sentinel
cannot read the chat and cannot cryptographically verify a quote, so it
takes a claim instead and treats it the way it treats everything an agent
says about itself: untrusted, on the record, and checked. The design is
deterrence plus audit plus spot-checks — a fabricated claim is
attributable, logged, and eventually caught, not structurally prevented.

```
POST /v1/sentinel/requests { capability, arguments, ...,
  user_authorization: { quote, quoted_at, context, interpretation, action_ref } }
```

`quote` is the exact verbatim message; `quoted_at` an ISO timestamp;
`context` one line on what the agent proposed just before it; `interpretation`
what the agent believes the message authorizes, in its own words;
`action_ref` the request (or the capability and arguments) the claim backs.
Only `skipsy` and `marley` (`Sentinel::Claims::KNOWN_AGENTS`) may claim at
all; a claim missing a field, dated more than the freshness window ago (60
minutes), dated in the future, or from any other agent is **rejected
outright** — logged, and the request proceeds exactly as if none were sent.
A claim never reaches a capability whose handler says `requires_person`,
even under a `confirm` rule naming it exactly: that guarantee holds against
an admin's own `allow` rule, so it certainly holds against a chat quote.

A claim that passes intake is judged by **the rubric**
(`Sentinel::Claims::Rubric`, an LLM under the `sentinel-reviewer` role) on
five checks, all of which must hold:

| check | asks |
|---|---|
| authorization | does the quote, read plainly, authorize this action? |
| specificity | vague enthusiasm ("nice", "sweet") is not authorization; the quote must name the action or be an unambiguous reply to a concrete proposal of it |
| recency and order | does the quote read as coming after the proposal, in reply to it? |
| scope match | does the interpretation stay inside what the quote says — "try it again" authorizes one retry, not a standing grant |
| stakes proportionality | a destructive, irreversible, money-moving, or capability-granting action needs an explicit, specific quote |

Any check failing **escalates to a person, exactly as today** — the claim
bought nothing, and the next `Sentinel::Claims.elevated_scrutiny_count`
(default 20) claim-backed requests from that agent are spot-checked
regardless of stakes or the random rate (raising what is owed, never
lowering it). A judge that cannot be reached or declines fails closed to
escalate, never to allow, and counts against hob, not the agent: no
scrutiny is armed.

A claim that passes every check **lets the request skip the tap** — unless
a spot-check fires, reusing the very same pending-request flow a `confirm`
rule already uses (`ask_person!`, the admin page, the companion app's
Allow/Deny): the rationale quotes the claim back, and the person's tap
settles both the request and the claim. A spot-check fires:

| when | rate |
|---|---|
| the capability is on the high-stakes list | always (`Sentinel::Claims.high_stakes_capabilities`; default: `mail.send`, `mail.reply`, `budget.transaction.create`, `budget.transaction.update`, `hob.mission.create`, `hob.schedule.create`, `hob.schedule.cancel`, `calendar.push`, `todo.drop`) |
| the agent is under elevated scrutiny | always, counting down `claim_scrutiny_remaining` (a high-stakes request, checked anyway, spends none of it) |
| neither of the above | randomly (`Sentinel::Claims.spot_check_rate`; default 5%) |

All four — the rate, the high-stakes list, the freshness window, and the
elevated-scrutiny count — are env-configured
(`HOB_CLAIM_SPOT_CHECK_RATE`, `HOB_CLAIM_HIGH_STAKES_CAPABILITIES`,
`HOB_CLAIM_FRESHNESS_MINUTES`, `HOB_CLAIM_ELEVATED_SCRUTINY_COUNT`).

**Trust consequences.** Denying a spot-checked request is not, by itself,
saying the quote was made up: the person may have said it and changed
their mind. A plain deny logs the claim `declined` and nothing else
happens. Only a deny that says the quote was never said — "I never said
that" on `/admin/sentinel`, `fabricated: true` on
`POST /v1/sentinel/requests/:id/decide`, `FABRICATED=1` on
`hob:sentinel:decide` — logs the claim `fabricated` with the quote and who
said so, freezes the agent's capabilities (every new request denied at the
gate, whatever it asks for, and its requests already pending can be denied
but not allowed), and re-arms scrutiny. A person has to clear it
explicitly: `principal.unfreeze_capabilities!`, or Unfreeze on its card at
`/admin` (`POST /admin/principals/:id/unfreeze`). Allowed, the claim is
logged `confirmed` and nothing else happens. Either way, who settled it and
when go in the claim's `spot_check`.

Every claim is logged exactly once in `authorization_claims`, whatever came
of it — `rejected`, `unused` (intake passed but the rule's effect was never
`confirm`), `insufficient`, `backed`, `spot_checked`, `confirmed`,
`declined`, or `fabricated` — append-only, never deleted, like
`sentinel_requests`, and realm-scoped by the request's realm, so a quote is
no more visible than the request it backs. An agent attaches a claim as
`user_authorization` on `POST /v1/sentinel/requests`, or, over MCP, as the
`user_authorization` argument every tool offers a known claimant.

### Releases

Words do not go down. An agent asking from `intimate` may have read anything
up to `intimate`, so a handler refuses to put what it sends where a lower
realm will see it: a `personal` screen, a `household` reader. That rule is
structural and stays the default. A **release** is the one way past it: a
person lets a named agent send things down through one capability, and
every such request is read, whole, before it goes.

```sh
bin/rails "hob:sentinel:policy[meluzina,display.*,allow]" \
  RELEASE='{"down_to":"personal","default":"personal","effect":"review",
            "guidance":"Geology, weather, music, what she is reading. Nothing about him, or the two of them, or anything said in their DM."}'
```

| key | |
|---|---|
| `down_to` | the lowest realm this grant may release to. Below it, the handler refuses as it always has. |
| `default` | where something with no place of its own lands (a board no rotation names yet). Without one, such a thing stays at the request's realm. |
| `effect` | `review`: the release reviewer reads it. `confirm`: a person does, every time. |
| `guidance` | what this agent may send down, for the reviewer. It is an allowlist: what it does not cover is refused. |

How one request goes:

1. **The handler says where it would land** (`Sentinel::Native::Base.sink`):
   for `display.show` and `display.send`, the lowest of the displays named;
   for `display.rotation.add`, the display; for `display.board.put`, nowhere
   of its own, so the grant's `default`. A handler with no `sink` can never
   release. The target is never the agent's to choose.
2. **Only a request going down is a release.** Asked from the sink's realm
   or below it, nothing here happens. Asked from above with no release on
   the rule, or for a sink below `down_to`, the handler refuses as before.
3. **It is the second question.** The rule's effect, constraints and limits
   are judged first, as for any request. A request they deny is not read.
   One a person must confirm anyway is theirs to read, and its rationale
   says it goes down.
4. **The release reviewer** (`Sentinel::Release::Reviewer`, role
   `sentinel-releaser`) is shown the realms and what each holds, where the
   request was asked from, the destination and who can see it, the grant's
   guidance, and every argument. It answers approve, deny, or escalate, as a
   hob completion kept at the realm the words came from. Unsure,
   unreachable, or declining, it hands the request to a person. A picture
   goes to a person without it: it does not read them.
5. **Released, the request runs at the sink's realm**
   (`SentinelRequest#acting_realm`), not the agent's. What it makes is
   stamped there, anything it reads live is read there, and RLS hides
   everything above. So the arguments that were read are all that went
   down. The request row stays at the realm it was asked from, with the
   crossing in `release`: `{ from, to, sink, effect, verdict, rationale,
   completion, model }`.

Who can see a display is part of what the reviewer is told. Say it once,
per display, at `/admin/displays`, in the app's Displays, with `PATCH
/v1/displays/:id { audience }`, or `bin/rails
"hob:display:audience[desk-trmnl]" AUDIENCE='On Jenner's desk: in view on
video calls, and of anyone who walks in.'` Each of those also lists the
grants that can release onto the display.

**Only a person gives one,** to one agent by name: a rule for every agent
cannot carry a release, and the steward never sets or widens one. A person
sets it on the grant's page at `/admin/grants`, in the companion app's
Grants, with `POST /v1/sentinel/policies/:id/revise { release }` (`{}` takes
it away), or with `hob:sentinel:policy` as above (`RELEASE=none`). The page
and the app offer it only where it would do something: on a rule covering a
capability that lands somewhere (`lands`). Each change is a
`guidance_changes` row (`old_release`, `new_release`). An agent
reads its release in the description of each tool it could apply to, and
`display.list` marks a display it reaches that way `read_first`.

**Recall.** What went down is the sentinel history filtered to Releases
(`/admin/sentinel`, the app's History, `GET /v1/sentinel/history?kind=releases`,
or `bin/rails hob:sentinel:releases`), newest first. A released request's
own page, there and in the app, has Recall (`POST
/v1/sentinel/requests/:id/recall { rationale? }`,
`bin/rails "hob:sentinel:recall[<request>,jenner]" RATIONALE='...'`), which
says it should not have: what it put up comes down (its posts are
cleared; a board it made is deleted, and leaves its rotations), the grant's
release drops to `confirm` so a person reads the next one, and the request
says who recalled it and why.

**What the reviewer is not.** It reads for what a bystander would see. It
does not stop an agent hiding words on purpose (an acrostic, numbers that
spell something), and it does not know what a person privately holds
secret: a fact that looks mundane passes. The first is outside the threat
(an over-eager agent, not a hostile one, and an audience that is only
whoever is in the room). The second is why guidance says what may go, not
what may not. DESIGN.md's rule that declassification is a human act still
holds for everything kept: a release moves no stored row to a lower realm.
It lets new words be written there.

### Missions

```
POST /v1/missions { assignee, title, brief?, payload?, priority?, realm?, attachments? }   a person
POST /v1/missions/lease { wait?, lease? }        → the mission + lease_token, or { status: "empty" }
POST /v1/missions/:id/heartbeat { lease_token, lease? }
POST /v1/missions/:id/complete  { lease_token, result }
POST /v1/missions/:id/fail      { lease_token, error }
POST /v1/missions/:id/cancel                                                  a person
GET  /v1/missions?status=  ·  GET /v1/missions/:id?wait=
GET  /v1/missions/:id/attachments/:digest        one of its images, the bytes
```

The kat workers' protocol, generalized: passive queue, active worker;
lease / heartbeat / release; an expired lease requeues; `status: "empty"`
is a fine answer. `lease` long-polls up to 30 seconds so a poller that
would rather wait than spin can. The lease token is the proof of holding;
a worker whose lease expired and was re-leased elsewhere can no longer
report. Missions carry a realm and sit behind RLS like conversations, and
a mission can't be addressed to a principal whose clearance can't see it;
one queued without a realm goes at the lower of the caller's clearance and
the assignee's. `attachments` are up to five image blocks, as a message's
content takes them, kept in `blobs` at the mission's realm; the mission
names each by digest, and only those digests are served from it. The
companion app's share sheet (clients/ios, "Share to Hob") queues them, and
`hob.mail.send_files` attaches one by digest, so a photo goes from the
phone to a confirmed mail without its bytes passing through the agent.

A request made while on a mission passes `mission: <id>`; it lands on the
request row and in the reviewer's brief, so the audit trail reads "Muse,
on *Plan Tessa's week*, asked for `hob.complete`".

## Petitions and the forge

Writing a policy row for every capability every agent might ever want is
the kind of chore that means it never gets done, and the agent just gets
`no policy permits`. So the sentinel takes **petitions**: an agent says what
it wants to be able to do, and hob decides how to make that so.

```
POST /v1/sentinel/petitions { want, capability?, arguments?, reason?, mission? }
→ 201 { id, status: granted|pending|building|proposed|denied, action, decided_by,
        rationale, capability, effect, spec?, pull_request?, ... }
GET  /v1/sentinel/petitions/:id?wait=25
POST /v1/sentinel/petitions/:id/decide { decision: grant|build|deny, capability?, effect?,
                                         constraints?, limits?, guidance?, spec?, rationale,
                                         unbounded? }   a person
```

The charter and the day's limit answer in the request. The steward itself
decides in a job (`StewardJob`), and the `POST` waits up to 20 seconds
(`Sentinel::STEWARD_WAIT`) for it, so most petitions still come back
decided. One that does not is `pending` with `deciding: true` and no
`action`: it has landed, so do not send it again; `GET` it with `wait`,
which returns as soon as the steward has answered. A person may decide a
petition the steward is still on, and the steward's answer is then dropped.

A petition names one capability, but some are one tool in several parts. A
grant of `browse.open` carries `browse.act`, `browse.snapshot`,
`browse.sessions` and `browse.close` (`Steward::COMPANIONS`): each works only
on a session the agent opened itself, so the opener is the gate, and the rest
are written as `allow` rules with their own limits. A companion the agent
already holds a rule for, or that any rule denies, is left as it is.

An agent on hob's MCP endpoint (`/v1/sentinel/mcp`) petitions with the
`sentinel_petition` and `sentinel_petition_status` tools instead. They are
offered only when its charter allows petitions ([CLAUDE_CODE.md](CLAUDE_CODE.md), *Agents*).

### The steward

`Sentinel::Steward` is the reviewer's counterpart for petitions: an LLM
(role `sentinel-steward`, the strongest model, since petitions are rare)
that reads the want, the agent's stated reason and example arguments, the
mission it is on, its request and petition history, the capabilities it
already has, and the ones it could be given, and answers one of:

| action | what happens |
|---|---|
| `grant` | a `sentinel_policies` row for (agent, existing capability) at an effect; the agent can ask at once |
| `build` | a capability spec is drafted and a build mission goes to the forge; a PR follows |
| `refer` | the petition is `pending` for a person, with the steward's recommendation attached |
| `deny` | refused, on the record |

**The charter** is the steward's policy: the rule for the pseudo-capability
`sentinel.petition`, resolved like any other (per agent beats every agent).
Its effect says how far the steward may go alone; its `guidance` is the
brief ("Muse acts for Tessa. Reads of household planning data are fine;
anything touching another person's private matters needs me; build what
planning needs"); its `limits` cap `per_day` petitions (default 10) and
`builds_per_day` (default 3).

| charter effect | the steward may |
|---|---|
| none / `deny` | nothing: the agent cannot petition (denied by policy) |
| `confirm` | recommend only; every petition is referred to a person |
| `review` | grant existing capabilities; builds are referred with the spec drafted |
| `allow` | grant, and dispatch builds to the forge |

**Structural caps** hold whatever the LLM says. A grant is at most `allow`
for a `read` capability and at most `review` for one that acts (a person can
loosen it afterwards). A capability above the agent's clearance is never
granted; nor is one an existing rule denies — a person's `deny` is kept, the
petition is referred. An exact rule the agent already has keeps its
effect — grant never loosens or tightens it — but a `want` that reads as
scoping the same capability differently (skipsy asking for `browse.open`'s
guidance to also cover read-only parcel tracking, having already been
granted it for Amazon order pages, or `records.put`'s `^amazon` collection
pattern to also admit `fsa-claims` once a person approved that collection)
updates its guidance and constraints instead (`SentinelPolicy#update_scope!`,
logged as a `guidance_changes` row; see "Policies"); a charter of `confirm`
still refers a scope change to a person, same as any other grant. An unreachable or refusing steward refers. A `build` verdict
with an incomplete spec, an invalid name, or a name that already exists is
referred
too, never built.

A person settles a pending or failed petition with `decide`: `grant`
(optionally with their own capability, effect, constraints, limits, and
guidance — no caps apply to a person), `build` (from the steward's spec, or
one they pass), or `deny`. The constraints, limits, and guidance the steward
proposed are kept in the petition's `spec`, and a new grant takes each one
the person leaves out; granting without them is said outright
(`unbounded: true`, `UNBOUNDED=1`). A rule the agent already holds keeps its
own unless the person gives others. `hob:sentinel:pending` lists petitions beside
requests; `hob:sentinel:petition[id,grant|build|deny]` decides from a
terminal.

### The forge

The forge is a mission worker. It is a `worker` principal
(`hob:forge:setup`) and `bin/forge` is its loop; the build itself needs a
checkout of this repo, Claude Code, `git`, `gh`, and a Postgres:

```
lease a forge.capability mission
  git worktree add ../hob-forge/<branch> origin/main; copy local config in
  bundle, db:test:prepare             so the implementer's own test runs can boot
  claude -p < .forge/BRIEF.md         headless; edits accepted, shell allowlisted
  (REFUSED.md written? fail the mission with the reason)
  commit anything left uncommitted; bundle, db:test:prepare again, db:migrate + commit structure.sql if a migration was added,
  bin/rails test; require a handler under sentinel/native/
  git push; gh pr create              the PR body carries petition, spec, acceptance, summary
complete the mission { pull_request, branch, capability, commit, summary, cost }
```

Where that runs is the point. With `--coder`, the loop builds nowhere near
itself: for each mission it creates a fresh Coder workspace on the agent
sandbox (agentbox: gVisor, an egress allowlist, and nothing of ours inside
but the sandbox's own GitHub and Claude tokens under `/secrets`), copies the
mission's payload in, runs the very same build there as `forge-env bin/forge
build`, polls for the report it writes, and deletes the workspace. A build
whose process is gone with no report (it never started, or was killed) fails
the mission at once with the end of its log, rather than when the three-hour
wait runs out. The workspace is named for the mission
(`forge-<the id's last eight>`), and the loop looks for it before creating
one: a loop that dies mid-build (the forge redeploys with hob, and a deploy
replaces it) leaves the build running in there, the mission's lease lapses
within ten minutes, and whichever loop leases it next adopts the workspace,
polls for the report the first build writes, and deletes it, rather than
building twice. The box
running the loop then holds only the forge's hob key and a Coder token, and
never runs Claude Code, `gh`, or the tests itself, so nothing the
implementer does can reach that box's secrets. Without `--coder` the build
runs beside the loop, which is fine for a laptop and nothing else. The
workspace image (`agent-workspace-hob`, in the infra repo under
`agentbox/coder/workspace-hob`) carries Ruby, Postgres with pgvector, and
this repo's gems; `forge-env` starts the database and exports the tokens.
The loop itself is `Dockerfile.forge`: Ruby, the `coder` CLI, `bin/forge`,
`lib/forge*`, and the client gem, built by Coolify from this repo on every push so it tracks the
code, and configured by the four variables alone.

The brief tells the implementer exactly what to touch (a
`Sentinel::Native` handler, its `HANDLERS` entry, tests, the two doc tables)
and what not to (policy, the gate, the reviewer, the steward, config,
secrets, network, gems), and to write `.forge/REFUSED.md` and stop if the
spec cannot be met inside those lines. Heartbeats keep the lease while
Claude works; a failed build fails the mission, which fails the petition,
which pings a person with the retry command.

The PR is the human gate. Merge it, deploy, and `hob:capabilities:sync`
(the entrypoint runs it at every boot) upserts the new `Capability` row;
`Capability`'s `after_create` finds the petitions waiting on that name and
writes their grants. The agent, polling its petition, sees `proposed`
become `granted` and asks. Close the PR unmerged and deny the petition to
refuse instead.

Nothing about the forge is specific to petitions: any `forge.capability`
mission with a spec in its payload builds. A person can queue one by hand.
The forge also takes `forge.upkeep` missions, which keep the household's
other apps current ([SCHEDULES.md](SCHEDULES.md), "Upkeep").

### Trajectories

What Claude Code did on a mission is kept beside it. The build
(`bin/forge build --trajectory FILE`) packs the session files Claude Code
wrote under its working directory since it began, subagents' included
(`Forge::Trajectory`: gzip over one JSON object), and writes the pack
before its report. The loop fetches it before the workspace is deleted and
hands it to hob while it still holds the lease:

```
POST /v1/missions/:id/trajectory { lease_token, archive }    # base64 of the pack
```

Whether the build worked or was refused makes no difference: a failed
build's sessions are the ones most worth reading. A build that died with
no report, or ran out its three hours, leaves none, since nothing packed
them. Losing a trajectory never fails a mission.

- **Rows.** `Trajectories.store!` keeps one `mission_trajectories` row per
  session file, gzipped, at the mission's realm (a session holds the brief
  and everything the build read). A file handed in twice replaces itself; a
  mission built twice keeps both attempts' sessions.
- **Secrets.** Before packing, every token in the build's environment and
  every file under `/secrets` is replaced by `[secret]` wherever it
  appears. A session longer than 24 MB keeps its first 400 lines and its
  last 1200.
- **Reading them.** The admin pages have a **Forge** section: the forge's
  missions, newest first, by kind and state; and for one mission what it
  was handed, its report, and each session as steps (what it was told, what
  it said, each tool call with what came back), with the session file to
  download. Long texts are cut at 6,000 characters on the page and whole in
  the file.

Nothing prunes them yet.

### Trust

The spec reaching the forge was written by the steward from an untrusted
want, so it is treated as a product request, not as instructions about the
repository, and the implementer is told so. What the build can do is bounded
three ways: the brief's do-not list, the shell allowlist Claude Code runs
under (`FORGE_CLAUDE_ARGS` to change it), and the merge. Cost lands where it
should: the steward's completion is a ledger row against the petitioning
agent (`ref: petition/<id>`), and the forge's Claude Code spend is reported
on the mission and in the PR.

## The Muse loop

```
loop:
  mission = POST /v1/missions/lease { wait: 25 }
  if mission.status == "empty": continue
  while working:
    POST /v1/sentinel/requests { capability, arguments, reason, mission: mission.id }
      → completed: use result
      → pending:   GET /v1/sentinel/requests/:id?wait=25 until settled
      → denied:    tell the user, do without
    nothing on offer fits?
      POST /v1/sentinel/petitions { want, capability, arguments, reason, mission: mission.id }
      → granted: ask for it now · building/proposed: finish without it, try another day · denied: do without
    POST /v1/missions/:id/heartbeat { lease_token }
  POST /v1/missions/:id/complete { lease_token, result }
```

Tessa (through chatelaine, eventually) queues missions for Muse; Muse
polls, works, asks the sentinel for what it needs along the way, and
reports. Muse never holds anything but its own agent key.

[MUSE.md](MUSE.md) is this loop written for Muse itself: the endpoints its
key reaches, the request and mission shapes, the rules of conduct, and the
schedule to poll on. Hand it to Muse when asking it to build the connector.

## Setting one up

```sh
bin/rails "hob:agent[muse,household]"                        # prints the key once
bin/rails "hob:sentinel:policy[muse,*,review]" \
  GUIDANCE="Muse acts for Tessa on household planning. Deny anything touching other people's private matters."
bin/rails "hob:sentinel:policy[muse,hob.usage,allow]"
bin/rails "hob:sentinel:policy[muse,hob.complete,review]" \
  CONSTRAINTS='{"role":["cheap-classifier","extractor"]}' LIMITS='{"per_day":100,"cost_per_day":2}'
bin/rails "hob:sentinel:policy[muse,hob.mission.create,confirm]"
```

Or skip the per-capability rows and let petitions fill them in:

```sh
bin/rails "hob:sentinel:charter[muse,allow]" LIMITS='{"per_day":10,"builds_per_day":2}' \
  GUIDANCE="Muse acts for Tessa on household planning. Grant reads of planning data freely; anything about another person's private matters is mine to decide. Build what planning needs."
bin/rails "hob:forge:setup[forge]"                           # the builder's key, shown once
HOB_URL=https://hob.example HOB_KEY=<forge key> \
  CODER_URL=https://agentbox.example CODER_SESSION_TOKEN=<coder tokens create> bin/forge --coder   # or the same four vars on the Dockerfile.forge service
export HOB_NOTIFY_URL=https://ntfy.sh/<topic>                # on the hob box: pings when a person is needed
bin/rails "hob:channel[muse,https://ntfy.sh/hob-muse]"       # muse's own channel: its missions are announced there
bin/rails hob:sentinel:pending                               # requests and petitions waiting
bin/rails "hob:sentinel:petition[<id>,grant]" EFFECT=review  # or build, or deny
bin/rails "hob:key[jenner,phone]"                            # a person's key for the companion app (clients/ios)
export APNS_KEY=... APNS_KEY_ID=... APNS_TEAM_ID=...         # on the hob box: pushes to the phones that registered
```

The same rules over HTTP with a person's key: `GET/POST/PATCH/DELETE
/v1/sentinel/policies`, `POST /v1/sentinel/capabilities` to register a
surface's webhook or poll capability, `POST /v1/sentinel/petitions/:id/decide`.
The gem wraps them (`hob.sentinel.set_policy`, `hob.sentinel.register_capability`,
`hob.sentinel.decide_petition`).

A surface receiving the webhook venue verifies `X-Hob-Signature` with
`Hob::Webhook.verify(secret:, signature:, body:)` and answers JSON; a
surface fulfilling the poll venue runs `hob.missions.work { |mission| ... }`.

## Schema

```
capabilities       name PK-ish, description, input_schema, kind, realm, venue, config, enabled
sentinel_policies  principal_id?, capability (name|glob|*), effect, constraints, limits, guidance,
                   release ({ down_to, default?, effect, guidance? }: Releases)
surface_correspondents  plugin, agent: which surface may leave news in whose inbox; a person adds the row
sentinel_requests  ulid, principal (agent), capability, arguments, reason, surface, realm,
                   status, decision, decided_by, rationale, decider?, review, result, error,
                   mission_id?, on_mission_id?, decided_at, executed_at,
                   release? (a request that went down: from, to, sink, verdict)  [RLS]
missions           ulid, assignee, created_by?, title, brief, payload, priority, realm,
                   status, attempts, lease_token, leased_at, lease_expires_at,
                   result, error, sentinel_request_id?                           [RLS]
authorization_claims  ulid, principal (agent), sentinel_request, quote, quoted_at, context,
                   interpretation, action_ref, realm, status, rejection_reason?, rubric,
                   spot_check, decided_at    the user-authorization claims a request carried,
                   and the decision each one drove — never deleted               [RLS]
principals.capabilities_frozen_at/_reason   set by a fabricated claim (Trust consequences);
                   every request denied at the gate until a person clears it
petitions          ulid, principal (agent), want, capability_name?, arguments, reason, surface,
                   realm, on_mission_id?, status, action, decided_by, rationale, decider?,
                   review, effect, spec, sentinel_policy_id?, mission_id?, pull_request?,
                   error, decided_at, settled_at                                 [RLS]
principals.kind    + agent
devices            principal (a person), platform, token (APNs, unique), environment sandbox|production,
                   name, app_version, last_seen_at, last_pushed_at        the companion app's phones
principals.channel an ntfy topic URL: hears missions queued for it, and the outcome of missions it queued
todo_backends      where todos live, realm-scoped: what the todo.* capabilities reach (TODOS.md)       [RLS]
calendar_contributors  owner (a person), agent: who may push events for whom; a person adds the row
calendar_events    ulid, source_agent, owner, calendar, uid (unique together), start_at, end_at, all_day,
                   busy, status, visibility free_busy|details, title?, location? (details only)
calendar_backends  where calendars are read from, realm-scoped: what calendar.* reaches (CALENDARS.md)   [RLS]
mail_backends      the household's mail accounts, realm-scoped: what mail.* reaches (MAIL.md)            [RLS]
browsers           the household's real browsers, realm-scoped: what browse.open reaches (BROWSE.md)   [RLS]
shell_hosts        machines an agent may run commands on, realm-scoped: what shell.* reaches (SHELL.md)  [RLS]
mission_trajectories  what Claude Code did on a forge mission: one gzipped session file a row, at the mission's realm  [RLS]
code_repos         a GitHub repo that is one agent's workshop, realm-scoped: where code.start's work lands (CODE.md)  [RLS]
browse_sessions    a tab an agent opened, for a goal: what binds each browse.act to a judged open     [RLS]
```

## Open questions

1. **Pending-request notification.** A `confirm` rule is only as good as
   how fast a person sees it. chatelaine's inbox is the natural place;
   until then, `hob:sentinel:pending` from a terminal, and `Notify` posts
   to `HOB_NOTIFY_URL` (an ntfy topic; `HOB_NOTIFY_TOKEN` if it needs one) when a petition needs a person, a
   build is dispatched, a PR opens, or a build fails, and a pending
   *request* pings through the same hook. Every ping also reaches the
   companion app (`clients/ios`) on every person's registered phone
   (`Push`, over APNs), where the petition or request opens to be decided;
   that is the inbox until chatelaine has one. Missions have
   their own channels: each principal may carry a `channel` (`hob:channel`),
   and a mission is announced on its assignee's when queued and reported
   on its creator's when it settles, so two agents on one household do not
   hear each other's work.
2. **Reviewer memory.** The brief carries the agent's last ten requests.
   Whether the reviewer should also see the household's standing
   observations about the agent (the memory plane, when it exists) is a
   v3 question.
3. **Agent → agent.** `hob.mission.create` lets one agent hand another
   work through the sentinel. Whether missions should carry a chain of
   custody (who asked whom, on whose mission) beyond `created_by` and
   `on_mission_id` depends on whether a second agent ever shows up.
   `hob.agent.message` (petition `01M2VP8G1XMP10SPZ29XTV659N`) is the
   lighter form: a plain-text note to a named agent at the capability's
   tier, stored in `agent_messages` with the request that sent it, read by
   polling `inbox`; a persona it is for is woken to read it (IRC.md, "Woken
   by news"). The recipients a grant allows are its `to` constraint;
   the body is handed to the reader as another agent's words, not as an
   instruction, and grants the reader nothing. An agent cleared above the
   tier is refused as a recipient unless a person opens its inbox with
   `hob:inbox[<agent>,open]`: that lets lower-tier words into a
   higher-cleared agent's context, and its replies travel back down.
4. **Streaming results.** `hob.complete` through the sentinel is blocking;
   the request row is the only delivery. Fine for planning-sized calls;
   revisit if an agent wants a narrator-length generation.
5. **What the forge may build.** Today: native handlers over hob's own
   data and models. A want that needs a new integration (a bank, a
   smart lock) needs a surface or a provider first; the steward should
   say so rather than draft a spec the forge will refuse. Whether the
   forge should also be allowed to add a webhook capability's *receiving*
   side to a surface's repo is a question for when a surface asks.
6. **Steward memory.** The steward sees the agent's last ten requests and
   petitions. Whether a denied petition should stay denied for re-asks
   phrased differently (the request rule in MUSE.md) or be judged afresh
   is left to the reviewer's judgement and the history in its brief.
