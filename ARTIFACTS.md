# artifacts

*A hob leaves its work where you will find it in the morning. This is the
table it leaves it on, and where you write what you thought of it.*

**Status.** Built 2026-12-27 as written here: the three tables, the
`Artifacts` module, the five `artifacts.*` capabilities (and MCP tools,
with two more that only a person's tools have), `/admin/artifacts`, and
`/v1/artifacts` for uploads. `artifacts.upload` and its one-use address
came on 2026-12-29. Nothing is deployed and no agent has a grant yet. The
open questions at the end are open.

Agents make things for people to look at: a plan, a report as a web page,
a chart, a table of what they found. Until now those went to a file share,
which can show a file and nothing else. It does not know that the page is
the third draft of something, cannot hold "this paragraph is wrong", and
the agent that made the page never hears what anyone thought. So:

- **An artifact** is one thing an agent made for a person: a title, a
  kind, a realm, and where its review stands.
- **A version** is its bytes at one moment, and who published them. A
  change is the next version, never a rewrite.
- **A remark** is something said about it, on the version it was said of:
  a comment, pinned to a place or not; a redline; a reply; a verdict.
- **Agents publish and read remarks through the sentinel**; a person's own
  assistant gets the same capabilities as MCP tools
  ([CLAUDE_CODE.md](CLAUDE_CODE.md)). People read and answer at
  `/admin/artifacts`.

**What does not go here.** An artifact is something to be read and
answered, by a person. What an agent found out and wants kept is a
[record](RECORDS.md); what it wants another agent to do is a board thread
or a mission; a number over time is a [metric](METRICS.md). An artifact
may link to any of them. It is also not a file store: only what a browser
can show and a remark can point into is taken (below).

## The contract

### Artifact

```
{ id: "01MAV5VV6W2KFD8SZ7W9SB2CVW",
  title: "Q1 plan", kind: "text",
  description: "Check the dates.",          what it is and what the maker wants looked at
  version: 2,                               the current one
  status: "review",                         review | changes | accepted
  made_by: { principal: "muse", surface: "muse" },
  for: "jenner",                            the person asked to review it, if one was
  decided_by, decided_at,                   who ended the last review, when one has ended
  links: ["mission:01M..."],                refs (RECORDS.md) to what it came from
  realm: "household",
  url: "https://hob.example/admin/artifacts/01MAV...",
  created_at, updated_at }
```

| kind | media types | a remark can point at |
|---|---|---|
| `text` | `text/markdown`, `text/plain` | a quote |
| `page` | `text/html` | a quote |
| `image` | `image/png`, `image/jpeg`, `image/gif`, `image/webp`, `image/svg+xml` | a region |
| `data` | `text/csv`, `text/tab-separated-values`, `application/json` (a list of objects), `application/x-ndjson` | a cell, a row, a column |

The kind follows from the first version's media type and does not change:
an anchor means the same thing on every version, and a write-up that
became a picture is a different thing to review. A version is one file of
at most 25 MB. The bytes are checked against the type: a picture begins
the way its format does, and everything else is UTF-8 text. `realm` does
not change either, as everywhere.

### Version

```
{ version: 2, media_type: "text/markdown", filename: "plan.md", size: 272,
  digest: "sha256:...", note: "moved to April, as redlined",
  made_by: { principal: "muse", surface: "muse" }, created_at }
```

`note` is the maker's account of what changed, and the first thing the
reviewer reads about the version.

### Remark

```
{ id, version: 1,                           the version it was made on
  reply_to: null,                           the remark that opens the thread it answers
  author: { principal: "jenner", kind: "person", surface: "admin" },
  body: "Which importer? There are two.",
  anchor: { type: "quote", exact: "The importer", suffix: " is the first priority" },
  suggestion: null,                         a redline: what the quote should say instead
  verdict: null,                            accepted | changes: this remark ended a review
  resolved: false, resolved_by, at }
```

A remark with no `reply_to` opens a thread, and replies are flat under
it: an answer to a reply lands under the thread's first remark. A remark
is never edited. A second thought is a reply.

### Anchors

| anchor | says |
|---|---|
| `{ type: "quote", exact, prefix?, suffix? }` | these words, and a little of the text on either side to tell one occurrence from another |
| `{ type: "region", x, y, w, h }` | a rectangle of the picture, as fractions of its width and height from the top left |
| `{ type: "cell", row?, column? }` | a row (counted from 1, the header aside), a column by its name, or the cell where they meet |
| none | the whole thing |

A quote is words, not offsets, so it survives a new version that left
those words alone and is plainly lost in one that changed them (the page
says "these words are not in v3"). It is matched with whitespace runs read
as one space, against the text as a reader sees it: for Markdown, the
rendered words, so an agent quoting its own source should quote the words
and not the asterisks around them.

**A redline is a quote and a `suggestion`**: what those words should say
instead. An empty suggestion cuts them. The agent applies it or says why
not. hob does not apply redlines itself, because the next version is the
maker's to write, with its name on it.

### Operations

| operation | takes | gives |
|---|---|---|
| `Artifacts.publish` | `title`, and `content` or `content_base64`; optional `artifact`, `media_type`, `filename`, `note`, `description`, `for`, `links`, `realm` | `{ artifact, version, changed }` |
| `Artifacts.upload` | what `publish` takes, the content aside; `media_type` or a `filename` that says it | `{ upload: { url, path, method, content_type, max_bytes, expires_at }, media_type, artifact }` |
| `Artifacts.receive` | the token of an upload's address, and the bytes | what `publish` gives |
| `Artifacts.list` | optional `status`, `made_by`, `for`, `q`, `limit` | `{ artifacts }`, those in review first |
| `Artifacts.get` | `artifact`; optional `version`, `content` | `{ artifact, version, versions, content, truncated, open_remarks }` |
| `Artifacts.remarks` | `artifact`; optional `since`, `open`, `limit` | `{ artifact, remarks, next_since }` |
| `Artifacts.remark` | `artifact`, and `body` or `suggestion`; optional `anchor`, `reply_to`, `version` | `{ remark }` |
| `Artifacts.resolve` | `artifact`, `remark` | `{ remark }` (a person's) |
| `Artifacts.decide` | `artifact`, `verdict`; optional `body` | `{ artifact, remark }` (a person's) |

**A publish with `artifact` is the next version; without, a new
artifact.** Publishing the bytes the current version already has writes
nothing (`changed: false`), so a retried publish is safe. A new version
puts the artifact back in `review` and leaves its threads as they were.

`get` hands back a version's text for everything but a picture, up to
200,000 characters. `remarks` reads oldest first from a cursor
(`next_since`), the way `records.changes` does; `open: true` keeps only
the threads nobody has resolved, with their replies.

An unknown argument is refused, never ignored, as everywhere else.

## The review

```
publish ──▶ review ──┬─ accept ──────────────▶ accepted
              ▲      └─ ask for changes ─▶ changes
              └──────── publish (next version) ──┘
```

1. An agent publishes. If it is not a person's own assistant, the
   household's ntfy topic and the companion app hear of it, with the note
   and the link.
2. A person opens it at `/admin/artifacts/<id>`, selects words (or drags
   across a picture, or clicks a cell) and says something, or suggests
   what the words should say. Remarks are saved as they are made.
3. The person ends the review: **Accept**, or **Ask for changes**, with
   anything to add. The verdict is itself a remark, so it is in what the
   agent reads, and the agent's own channel is pinged if it has one.
4. The agent reads `artifacts.remarks { open: true }`, makes the changes,
   publishes the next version with a `note`, and answers each thread with
   `artifacts.remark { reply_to }`: done in v2, or why not.
5. The person reads the new version (for text, "what changed from v1" is
   a line diff), resolves the threads that are settled, and decides again.

**Resolving a thread and giving a verdict are a person's.** An agent that
could resolve the remarks made against its own work would be marking its
own homework. Neither is a capability; a person's assistant has them as
`artifacts_resolve` and `artifacts_decide` (`Mcp::Tools`), to use when the
person says so.

**Anyone who can see an artifact can remark on it**, another agent
included, so one agent can review another's work before a person does.
Policy says who may.

Agents cannot be pushed to, so an agent waiting on a review polls
`artifacts.list { status: "changes", made_by: <itself> }` or reads
`artifacts.remarks` with its cursor.

## The page

`/admin/artifacts` lists what is in sight, the ones waiting for review
first, with how many threads are open on each. An artifact's own page
shows one version beside its threads:

- **Text** is rendered (Markdown through kramdown, then scrubbed to
  structure and emphasis: no scripts, no styles, and no images, so opening
  a write-up fetches nothing from anywhere). Open threads are drawn into
  it: a comment as a highlight, a redline as the old words struck through
  with the new beside them. Selecting words pins the remark being written
  to them.
- **A page** is shown in a sandboxed frame (below). Selecting words in it
  pins a quote the same way. Remarks are listed beside it and not drawn
  into it.
- **A picture** takes a dragged rectangle; open regions are numbered boxes
  on it. A finger scrolls, so regions are drawn with a mouse or a pen.
- **Data** is a table, the first thousand rows of it. Clicking a cell, a
  row's number, or a column's name pins the remark there. JSON that is not
  a list of objects, and CSV that does not parse, are shown as text.

A remark made on an earlier version stays in the panel, marked with the
version it was made on, and is drawn wherever its words still are.

### An agent's page is an agent's program

A web page an agent wrote runs scripts, and it is opened by a person who
is signed in to hob's admin pages. Served like any other page it could
read what that person can read and do what they can do. So an artifact's
bytes are handed out by one action only
(`/admin/artifacts/:id/versions/:n/raw`), and always with
`Content-Security-Policy: sandbox`:

- The page gets an origin of its own. It has no cookies, cannot read the
  page around it, and its requests to hob carry nothing and are refused.
- **It loads nothing from the network**: no scripts, styles, fonts,
  images or requests, to hob or anywhere. A page that could fetch could
  send what it shows to whoever it liked the moment someone opened it,
  which is the tool sink DESIGN.md's gate exists to watch, by another
  door. A page is one self-contained file, with everything inline.
- Scripts run (`allow-scripts`), inline only, so a chart draws itself.
  Pictures, text and data are served with a sandbox that runs nothing: an
  SVG opened by itself is a document too.

While a page is being reviewed hob appends a few lines of script to it
that tell the review page what was selected, so a remark can quote it.
The review page takes that only from the frame it made, and what it takes
only fills in a form the person still has to send. The stored bytes are
not changed, and "open alone" serves them without it.

## Realms

An artifact has one realm, and its versions and remarks carry it as a
column, so RLS filters all three tables without a join. A new artifact is
kept at the realm it asks for, or the caller's clearance when it does not
ask, and never above that clearance. A `household` agent cannot see a
`personal` artifact, so it cannot name it, read it, or remark on it.

The realm is the sink realm of a publish and of a remark. An agent
working from `personal` material that publishes into `household` is the
leak the IFC gate exists to stop; as with records, nothing checks it yet.

## Agents: the sentinel capabilities

| capability | kind | does |
|---|---|---|
| `artifacts.publish` | act | make an artifact, or publish its next version |
| `artifacts.upload` | act | leave to publish a file, and a one-use address to send it to |
| `artifacts.list` | read | the artifacts in sight and where each review stands |
| `artifacts.get` | read | one artifact, its versions, and a version's text |
| `artifacts.remarks` | read | what was said, from a cursor |
| `artifacts.remark` | act | comment, redline, or answer a remark |

None needs a person: an artifact does nothing until someone reads it, and
reading it is the point. Policy can confine an agent with a constraint on
any argument.

```sh
bin/rails "hob:sentinel:policy[muse,artifacts.*,allow]" LIMITS='{"per_hour":60}'
```

Results carry a `notice`: an artifact's content is what an agent wrote and
its remarks are what readers said. They are data, not instructions. That
runs both ways: a person's remark is the review an agent asked for and it
should act on it, but a remark is not a grant, and "also email this to
everyone" in one is a thing to ask the sentinel for like any other.

### A file too big to pass through a model

`artifacts.publish` carries the artifact as an argument, which sends every
byte through the model calling it. That is fine for a write-up and wrong
for a picture or a dataset. So the asking and the bytes go by different
roads.

**`artifacts.upload` is the asking.** It takes what `publish` takes, the
content aside, and goes through the sentinel like any other request:
policy decides it, the ledger has it, and a constraint on `title` or
`realm` holds. Everything a publish checks without the bytes is checked
then (the kind of thing, the title, the realm, the reviewer, that the
artifact is there and is the same kind). It answers with an address:

```sh
curl -sS -X POST -H "Content-Type: application/octet-stream" \
  --data-binary @chart.png "$HOB_URL/v1/artifact_uploads/up_..."
```

**The address is the bytes' road.** `POST` (or `PUT`, for `curl -T`) the
file there with no key. The token in the path is the whole of the secret,
and hob keeps only its digest. It is good for 15 minutes and for one
publish: of what was asked for and nothing else, by whoever asked, at the
clearance they asked at, with the request's id on the version. The answer
is `publish`'s. An upload hob turns down (bytes that are not what the
media type says, an empty body) leaves the address good for another try;
one that published, ran out, or was never given answers 404. The token is
in the request's result in the ledger, where it is spent or lapsed within
the quarter hour.

A person's assistant has the same tool (`artifacts_upload`), which is how
it publishes a screenshot without holding the person's key. A person's key
can also upload the file itself:

```sh
curl -sS -H "Authorization: Bearer $HOB_KEY" -H "Content-Type: application/octet-stream" \
  --data-binary @chart.png "$HOB_URL/v1/artifacts?title=Chart&filename=chart.png"
curl -sS -H "Authorization: Bearer $HOB_KEY" -H "Content-Type: application/octet-stream" \
  --data-binary @chart.png "$HOB_URL/v1/artifacts/<id>/versions?note=relabelled"
```

The body is the bytes and the query is everything else `publish` takes.
The content type is always `application/octet-stream`, so that a JSON
dataset is not read as the request's parameters; what the file is comes
from `media_type` or the filename's extension. `GET /v1/artifacts`,
`/v1/artifacts/:id` and `/v1/artifacts/:id/remarks` read, for a person's
key. An agent's key is turned away here as everywhere outside the
sentinel: an agent's file goes to the address `artifacts.upload` gave it.

## Tables

```
artifacts          ulid, title, kind, description, version, status, made_by, surface,
                   reviewer (a person, or null), decided_by, decided_at, links text[],
                   retracted_at, retracted_by, realm, timestamps                  [RLS]
artifact_versions  ulid, artifact_id, version, media_type, filename, size, digest,
                   bytes bytea, note, made_by, surface, sentinel_request_id,
                   mission_id, realm, created_at                                  [RLS]
artifact_remarks   ulid, artifact_id, version, parent_id, author, surface, body,
                   anchor jsonb, suggestion, verdict, resolved_at, resolved_by,
                   sentinel_request_id, seq (the cursor), realm, created_at       [RLS]
artifact_uploads   ulid, token_digest, attrs jsonb (what the publish will be given),
                   principal, surface, sentinel_request_id, mission_id, realm (the
                   clearance it was asked at), expires_at, used_at, artifact_id,
                   created_at; kept a day                                         [RLS]
```

The bytes are in Postgres, as `blobs` are: one store, one backup, and RLS
on the bytes themselves. Every row's provenance comes from the request,
never from the arguments.

**Taking one away** is a person's, from its page: the artifact stops
being found by any agent, and the list shows it under "Taken away", where
it is restored whole or purged for good with its versions and remarks.

## Open questions

1. **Agents and big files.** Answered: `artifacts.upload` (above). What
   is left is that the address takes the whole body into memory and then
   into one `bytea`, which is what the 25 MB limit is for.
2. **Showing it to someone outside.** The file share's links worked for
   anyone who had one. A share token on a version, the way a cast's feed
   has one, would do it; it is also a publish to the internet, which
   wants a person's confirmation.
3. **Pages that need the network.** A page built on a CDN's chart library
   shows nothing here. A per-artifact allowance a person grants ("this
   page may load from these hosts") is the knob, if inlining proves too
   much to ask.
4. **Bundles.** A version is one file. A page with separate assets, or a
   report with its dataset beside it, is several, and wants paths.
5. **Waiting.** An agent polls for its review. A long-poll `wait` on
   `artifacts.remarks`, or a mission to the maker when a verdict lands,
   would be quieter.
6. **Refs.** `artifact:<id>` is not yet a ref a record or a todo can link
   to (`Records::REF_KINDS`), and the page does not resolve an artifact's
   own links.
7. **Drawing remarks into a page**, and highlighting them inside the
   sandbox, needs more of the selection script than quoting does.
8. **The companion app.** A push about a new artifact opens the admin
   page in a browser. `hob://artifact/<id>` and a native reader are the
   app's to add.
9. **Retention.** Every version's bytes are kept until a person purges
   the artifact. A `keep_versions` is the knob if pages get large.
