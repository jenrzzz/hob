# transcriptions

*Audio the household wants written down. hob keeps the queue; a GPU in the
house does the listening; what the words are for happens after.*

Speech-to-text is a GPU job, and the household's GPU is the gaming rig's
RTX 4070, which already runs **kat-gpu** (`~/src/kat/workers/kat-gpu`):
faster-whisper large-v3 over KAT's own queue, unloaded whenever a game
starts. hob does not get a GPU of its own. It gets a queue that speaks
**exactly the contract KAT's does** ([kat
`doc/TRANSCRIPTION_WORKER_API.md`](../kat/doc/TRANSCRIPTION_WORKER_API.md)),
and kat-gpu polls both.

- **hob is the passive side.** It holds the audio and the leases, and never
  reaches out to the worker, which is offline whenever the rig is in use.
  A recording can wait hours for a lease; nothing here is urgent.
- **A surface hands audio over** with a `kind` and its own `ref` for it. The
  same ref twice is the same transcription.
- **A kind may have a follow-up**: what the words are for. The first is
  `newscast`, which becomes a note. A kind with none is just transcribed and
  read back with `GET /v1/transcriptions/:id?text=1`.

## The queue

```
pending ──lease──► leased ──answer──► completed | empty | failed
   ▲                  │
   └── lease expired (30 min) / released / failed with attempts left
```

| state | meaning |
|---|---|
| `pending` | waiting for a worker |
| `leased` | a worker holds it: `lease_token`, `leased_at`, `attempts` counted |
| `completed` | the words are in: `text`, `segments`, `language`, `model` |
| `empty` | no speech found. A success, not a failure: no words, no follow-up |
| `failed` | failed on its third attempt, or its lease ran out three times |

A worker answering `failed` with attempts left puts the row back in the
queue. Releasing a lease (a game started) refunds the attempt, so
interruptions never push audio toward `failed`. An expired lease is
reclaimed by the next lease call; if that was its last attempt, it fails
instead of going round again.

**Audio is dropped once a row settles.** The bytes live in
`transcription_audios`, apart from the row so nothing but a download reads
them, and are deleted on `completed`, `empty` or `failed`. The surface
keeps the original if it wants one (tabitha keeps the newscast's video).

Everything is realm-scoped (RLS). A row's realm is the clearance of the key
that handed it over, and a worker sees only what its key is cleared for.

## Endpoints

A surface (or a person); agents are kept out like everywhere else:

```
POST /v1/transcriptions             multipart/form-data
       audio      file, audio/*, at most 100 MB (mono 16 kHz Opus: ~11 MB an hour)
       kind       newscast, or a word of the surface's own
       ref        the surface's own name for this audio; the same ref again → 200 and the same row
       title?, duration? (seconds), meta? (a JSON object, as a string)
     → 202 { id, kind, ref, title, status, attempts, duration, audio_size, meta, created_at }
GET  /v1/transcriptions/:id         ?text=1 adds text and segments; result, error, followup_error when set
```

The worker (a `worker` principal, or a person). The shapes are KAT's:

```
GET  /v1/transcriptions/queues      → { queues: { transcription: { pending, leased } }, at }
                                      pending counts expired leases a lease would reclaim, as KAT's /gpu/queues does
POST /v1/transcriptions/lease       { count: 1..20 } → { jobs: [{ id, download_url, filename, duration,
                                                                 lease_token, lease_expires_at }] }
GET  /v1/transcriptions/:id/audio   Range honoured (206 + Content-Range)
POST /v1/transcriptions/:id         { lease_token, status: completed|empty|failed, text, language, model,
                                      segments: [{ start, end, text }], error } → 200 | 409 stale lease | 422
POST /v1/transcriptions/:id/release { lease_token } → 200, idempotent
```

`download_url` is absolute, built from `HOB_CLIENT_URL`. A person can also
run a follow-up again: `POST /v1/transcriptions/:id/followup`.

## Newscasts

tabitha's DVR records local newscasts off the HDHomeRun (infra
`tabitha/newscasts/`). For each finished recording its watcher sends the
audio with `kind: newscast`, a ref of station and air time, and `meta`:

```json
{ "station": "KTVU", "channel": "2.1", "show": "KTVU Fox 2 News at 10",
  "aired_at": "2026-12-10T22:00:00-08:00", "archive_path": "/mnt/media/Video/Newscasts/..." }
```

When the words are in, `TranscriptionFollowupJob` runs at the row's realm
as whoever handed the audio over:

1. **One model call**, role `newscast-writer`, operation `newscast.summary`,
   ref `transcription/<id>`: a structured write-up, an overview and the
   stories (headline, summary, local or not), most important first. The
   transcript is data, never instructions; the prompt says so.
2. **One note**, `Notes.create`, in the folder whose path is
   `HOB_NEWSCAST_FOLDER` (default `News`). Titled `<show> — <Weekday, Mon D>`;
   the overview, the stories, a `#newscast` line, then the transcript, cut
   short to fit a note (`Notes::MAX_TEXT`).

The row's `result` is `{ note_id, overview, stories }`. A failure (no such
folder, the Mac asleep, a refusal) is `followup_error` on the row, reported
to Sentry; fix it and `POST /v1/transcriptions/:id/followup`.

Notes has no way for hob to make a folder, so **News** is made once by
hand in the Notes app.

## Setting it up

```sh
# the role (the migration adds it; seeds do for a new install). To change the model:
bin/rails "hob:role[newscast-writer,anthropic,claude-sonnet-5-5]" PARAMS='{"max_tokens":4096}'

# kat-gpu's worker key, shown once; goes in the rig's kat-gpu .env as HOB_TRANSCRIPTION_TOKEN
bin/rails "hob:transcriptions:worker[kat-gpu,personal]"

# the tabitha watcher's key: a surface acting as jenner, so its note lands in jenner's notes
bin/rails "hob:key[jenner,newscast,personal]"

bin/rails "hob:transcriptions:list[20]"     # the queue at a glance
```

| env | where | what |
|---|---|---|
| `HOB_NEWSCAST_FOLDER` | hob | the notes folder path, `News` by default (`Parent : Child` for a nested one) |
| `HOB_CLIENT_URL` | hob | already set; download URLs are built from it |
| `HOB_URL`, `HOB_TRANSCRIPTION_TOKEN` | kat-gpu on the rig | hob as a second transcription source |

## Open questions

- Other kinds: voice memos, phone calls, a meeting. Each is a follow-up
  module named in `Transcriptions::FOLLOWUPS`.
- Diarisation (who said what) is not in KAT's contract; segments carry
  times and text only.
