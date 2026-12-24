# ward

*The charm on the lintel. It does not stop the wind; it notices when a
window has been left open, and says so before the rain does.*

hob knows what the household's AI life costs, who asked for what, and what
every agent was allowed. The **ward** is where hob starts to know whether
the house is *safe*: what is exposed to the internet, whether the
scanners that check are still running, what a person has looked at and
decided to live with, and what has changed since they last looked. It is
the seed of a household protector: a thing that keeps watch across many
kinds of risk, tells a person only when telling is worth it, and, one day,
acts.

This document is the v1 design: a **findings ledger** fed by the existing
infrastructure audit, a **triage** that turns a diff into a phone
notification, and two **capabilities** so an agent can ask how the house
stands. The inventory and policy the audit checks against stay where they
are, in git; hob holds what changes over time.

## What it grows into

The horizon, so v1's shapes are chosen with it in mind:

- **More checks.** Log review (Traefik access logs, Authelia auth failures,
  `journald` on the hosts, Vaultwarden's admin log), certificate expiry,
  backup-restore verification, image CVE scanning, DNS drift against the
  Pulumi zones, new devices on the home LAN, credential-rotation
  reminders, breach notifications for the household's addresses. Each is a
  check with its own cadence; each posts runs in the same shape.
- **Knowledge.** When the memory plane (DESIGN.md Plane 3) lands, findings,
  acknowledgements, and notes become observations about host and resource
  entities, with provenance; the ward's notes are the first reviewed
  decisions the household writes down anywhere.
- **Acting.** Today the ward tells. Later, with a confirm in the loop, it
  could revoke a key, cancel a mission, quarantine a container, or queue a
  forge build for a fix. Every one of those is a sentinel capability with a
  `confirm` rule, so nothing new is needed to gate them.
  [THREATS.md](THREATS.md) gives it the trigger: a **threat**, something
  the ward is told rather than scans for, is what it acts *on*.

## Threat model

The ward watches for *exposure and drift*, not for an attacker already
inside. It trusts the scanner it runs (infra's `security/audit.py`, which
reads the Coolify API, DNS, and open ports and prints findings), and it
trusts hob. What it does not trust is the text: finding messages are built
from resource names, hostnames, and status strings that come from the
infrastructure, and one day from logs. The triage model is told they are
data and never instructions, and `ward.status` labels them the same way for
whichever agent reads them.

An agent that can ask `ward.status` learns the household's exposure. That
is sensitive, so both ward capabilities sit at `personal`, and no policy
grants them by default: a person writes the rule, per agent.

The ward does not scan from where hob runs. hob lives on cadance; a port
scan of cadance from cadance proves nothing. The worker runs on agentbox, a
different host, so scans of cadance and tabitha are from outside.

## Concepts

### Checks

A **check** is a feed the ward expects to hear from on a cadence: a slug
(`exposure`), a description, an `interval` and a `grace`. The first check
is infra's security audit, weekly, with a day of grace. A check that has
not had a *complete* run within interval + grace is **stale**, and
staleness is a finding like any other (level `error`, fingerprint
`stale`), because a scanner that stopped must not look like a clean house.

```sh
bin/rails "hob:ward:check[exposure,7,1]" DESCRIPTION="..."    # slug, interval days, grace days
```

The second is **patches** (`Ward::Patches`), which hob posts itself from the
inventory sync's read of Coolify's servers: each server's own weekly patch
check, as `WARN host: N security updates pending: openssl, ...`, `WARN
host: reboot required`, and a warning when Coolify's check is over 8 days
old or missing. The distro has already matched its packages against its
advisories, so ward takes its word rather than comparing package versions
it cannot order. A run is posted when what Coolify says changes, and daily
otherwise (interval and grace a day each), so a Coolify token that stops
working shows as a stale check. The Pis are not Coolify servers and are not
in it.

### Runs

A **run** is one posted report: the check, when it started and finished,
the exit code, the parsed lines, the counts, and the **diff** against the
findings on file (`new`, `reopened`, `resolved`, `expired_acks`). The
worker posts what `audit.py` printed, `LEVEL message` per line, and the
exit code. hob parses; OK lines are context and never findings.

**Exit 2 resolves nothing.** `audit.py` exits 2 when it could not finish:
a scanner outage, a missing dependency, a deliberately partial `--checks`
run. Its findings are recorded, but nothing absent from it is resolved,
since a scan that did not cover port 8888 cannot show that 8888 closed.
Only a complete run (exit 0 or 1) resolves, and only a complete run counts
toward the check's cadence.

### Findings

A **finding** is a WARN, FAIL, or ERROR line that persists across runs,
keyed by a fingerprint of (check, level, message). The same drift reported
week after week is one finding with a growing `occurrences`, not a new
alarm each time. A finding a complete run no longer reports is
**resolved**; if a later run reports it again it **reopens**, and that is
a change worth telling someone about.

A finding is in one of three states:

| state | meaning |
|---|---|
| `open` | reported, not resolved, and nobody has said "I know" (or their acknowledgement lapsed) |
| `acknowledged` | a person has looked, with a note and optionally an expiry |
| `resolved` | a complete run stopped reporting it |

**Acknowledging** is the reviewed-decision line of infra's `SECURITY.md`
("step-ca TCP 9000 is intentionally public, reviewed 2026-06-12"), with a
clock: `bin/rails "hob:ward:ack[<id>]" NOTE='proxy; auth required'
UNTIL=2026-12-01`. An acknowledged finding stays out of the open list and
out of the triage's attention until it expires, at which point it is open
again and the ward says so. No expiry means until it resolves.

### Notes

A **note** is free text a person attaches to a subject: a host, a Coolify
resource, a check. `bin/rails "hob:ward:note[vaultwarden]" BODY='2FA
enforced 2026-08; direct port reviewed.'` The triage reads the notes for
every subject in the run it is looking at, so what the household has
already decided shapes what it is told. Notes are the knowledge that
`exposure.yaml`'s `note:` fields and `SECURITY.md` hold today, in a place
that grows without a commit.

### The sweep

Every ingest sweeps, every status read sweeps, and `WardSweepJob` sweeps
hourly on hob's clock ([SCHEDULES.md](SCHEDULES.md)). A sweep raises
stale findings and expires acknowledgements; when it changes something
outside an ingest it writes a **sweep run** (no exit code, no lines) so
the change is on the record and triaged like any other. Idempotent,
cheap, quiet when nothing moved. `bin/rails hob:ward:sweep` does one by
hand.

### Triage

When a run's diff is not empty, `Ward::Triage` asks a model (role
`ward-triage`, Sonnet with a Haiku fallback) what to tell a person. It
sees the check and the run's outcome; the new, reopened, resolved, and
un-acknowledged findings; what is still open; what is acknowledged and
with what note; the notes on every subject involved; and the previous
triage's headline. It answers with a schema: `severity` (`quiet` | `info`
| `attention` | `urgent`), an 80-character `headline`, a `summary`, and
up to five `next_steps`. The verdict lands on the run with the
completion's conversation id, so "what exactly did the triage see" has the
same answer as any other hob call: the snapshot. Cost is a ledger row with
`ref: ward/<run id>`.

Then `Notify.person`: the household's ntfy topic and every phone running
the companion app, titled `ward: <headline>`, the summary and numbered
steps as the body, tagged by severity. **If the model cannot be reached
or declines, the ping still goes out** with a mechanical summary
("exposure: 2 new (1 FAIL), 1 resolved; triage unavailable"). A change in
the house's exposure is never swallowed. A run with an empty diff is
quiet: no model call, no ping.

## Capabilities

Three native capabilities (SENTINEL.md), all at `personal`, granted to an
agent only by a person's rule:

| capability | kind | does |
|---|---|---|
| `ward.status` | read | the checks with their last run and staleness, the open and acknowledged findings with notes, the latest triage |
| `ward.audit.run` | act | queue a `ward.audit` mission for the ward worker to run a check now; one at a time per check |
| `hob.ward.portcheck` | read | one TCP connect check from ward's own network against a host and port, for an agent to verify an exposure finding without shell access |

```sh
bin/rails "hob:sentinel:policy[butler,ward.status,allow]"
bin/rails "hob:sentinel:policy[butler,ward.audit.run,confirm]"
bin/rails "hob:sentinel:policy[butler,hob.ward.portcheck,allow]"
```

Threats add five more (`ward.threat.report`, `ward.threats`,
`ward.threat.note`, `ward.threat.accept_risk`, `ward.threat.standdown`);
see [THREATS.md](THREATS.md).

`hob.ward.portcheck`'s `host` is never the agent's word: it must already be
a literal address in **`HOB_WARD_SCAN_TARGETS`** (comma-separated), the
household's own list of what ward scans, set alongside it rather than
resolved by hob — so there is no DNS lookup to rebind. The inventory and
policy the audit itself checks against still stay in the infra repo, above;
this one list is the exception, scoped to the one capability that needs to
dial an address itself.

## The worker

`security/ward.py` in the infra repo, next to the audit it runs. Python,
standard library only, no Ruby on the runner. Two modes:

```
python3 security/ward.py run [--check exposure] [--from-file report.txt] [-- audit args]
python3 security/ward.py work [--wait 25] [--every 604800]
```

`run` executes `audit.py`, captures its lines and exit code with
timestamps, and `POST`s them to `/v1/ward/runs` with the worker's key,
retrying and spooling the report to `WARD_SPOOL` if hob cannot be reached
(a lost report becomes a stale check, which is noticed). `work` is the
forge's loop in Python: lease `ward.audit` missions, heartbeat while the
scan runs, post the run with the mission id, complete the mission; and
with `--every`, run the scheduled check whenever the last successful post
is older than the interval. One process is both the clock and the
on-demand worker. Since hob has a clock, the scheduled run is a hob
schedule instead (`ward-exposure`, a weekly `ward.audit` mission;
SCHEDULES.md), and the worker runs `work` without `--every`: it only
leases.

It runs as a Coolify app on **agentbox** from `infra/coolify/ward`, with
`HOB_URL`, `HOB_KEY`, `COOLIFY_BASE_URL`, and a **read-only**
`COOLIFY_API_TOKEN` (never the write token hob's provisioning holds).
`exposure.yaml` carries its row, `tier: private`, no routes, no ports.

## API

Agents get 403 everywhere here; they ask the sentinel.

```
POST /v1/ward/runs                  { check, exit_code, lines | output, started_at?, finished_at?, mission? }   worker or person
                                    → 201 { id, check, complete, counts, changes: { new: [finding…], reopened, resolved, expired_acks }, summary, triage }
GET  /v1/ward/runs?check=&limit=    person
GET  /v1/ward/runs/:id              person
POST /v1/ward/checks/:slug/run      person   queue the check for the worker now
GET  /v1/ward/status                person   checks, staleness, open and acknowledged findings, latest triage (sweeps first)
GET  /v1/ward/findings?state=open|acknowledged|resolved|all&check=
GET  /v1/ward/findings/:id          with the notes on its subject
POST /v1/ward/findings/ack          { ids, note?, until? }   several at once
POST /v1/ward/findings/:id/ack      { note?, until? }  ·  POST /v1/ward/findings/:id/unack
GET  /v1/ward/notes?subject=  ·  POST /v1/ward/notes { subject, body }
```

A finding: `{ id, check, level, subject, message, state, occurrences,
first_seen_at, last_seen_at, resolved_at, acknowledged_by, ack_note,
ack_until }`.

## Setting one up

```sh
bin/rails "hob:ward:setup[ward]"                   # the worker principal and its key, shown once; registers the exposure check
bin/rails hob:ward:status                          # checks, open and acknowledged findings, the latest triage
bin/rails "hob:ward:findings[open]" CHECK=exposure
bin/rails "hob:ward:ack[<id>,jenner]" NOTE='reviewed: intentional' UNTIL=2026-12-01
bin/rails "hob:ward:note[cadance,jenner]" BODY='8888 is a proxy; auth required on it'
bin/rails "hob:ward:runs[exposure]"
bin/rails "hob:ward:schedule[exposure]" CRON='0 4 * * 1' TZ_NAME=America/Los_Angeles   # the weekly run, on hob's clock
bin/rails hob:ward:sweep                           # by hand; WardSweepJob runs it hourly
```

On agentbox, the ward app from `infra/coolify/ward` with the key from
`setup`. The first run lands within the hour; the triage ping follows.

## Schema

```
ward_checks     slug PK, description, interval_seconds, grace_seconds, enabled, last_completed_at, last_run_id
ward_runs       ulid, check_slug, principal?, started_at, finished_at, exit_code?, complete, counts, lines,
                diff { new, reopened, resolved, expired_acks }, triage?, mission_id?
ward_findings   ulid, check_slug, fingerprint (unique per check), level, subject, message, occurrences,
                first/last_seen_at, first/last_run_id, resolved_at?, resolved_run_id?,
                acknowledged_at?, acknowledged_by?, ack_note?, ack_until?
ward_notes      ulid, subject, body, author?
```

Not realm-scoped: one class of data, read by people and by a
`personal`-tier capability, like `agent_messages`.

## Open questions

1. **The clock.** Settled: hob has one ([SCHEDULES.md](SCHEDULES.md)).
   The sweep is `WardSweepJob`, the weekly audit is the `ward-exposure`
   schedule, and the Coolify scheduled task is gone (2026-10-06).
2. **Structured audit output.** The worker posts text lines and hob
   fingerprints them; that is enough because `audit.py`'s WARN/FAIL/ERROR
   messages are stable per subject. A `--json` mode in `audit.py` with an
   explicit subject and code would make fingerprints immune to wording
   changes. Not needed yet.
3. **Acknowledging from the phone.** Settled: a ward notification opens its
   run in the companion app (`hob://ward-run/<id>`, `ward-threat/<id>`),
   which lists the findings and acknowledges them, one or many
   ([clients/ios](clients/ios/README.md)).
4. **A digest.** The ward is quiet when nothing changes, which is right for
   pings and wrong for a monthly "here is where the house stands". A
   scheduled digest through the same triage role, now that there is a
   clock.
5. **Findings as memory.** When Plane 3 exists, a finding's subject is an
   entity and an acknowledgement is an observation with provenance.
   Nothing in v1's shape prevents that migration.
