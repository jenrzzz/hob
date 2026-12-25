# the daybook

*Where a person is, and where they have been and what they were doing, in
words an agent can use and with no coordinates in them.*

[LOCATIONS.md](LOCATIONS.md) keeps a trail that only its person reads. This is
the narrower answer it left room for. hob puts the trail together with what
else the phone knows, and two things come out, each off until the person turns
it on (in the companion app, "My day"):

- **Presence**: now, told to [situation](SITUATION.md), so any agent that can
  already read a facet of that realm has it.
- **The log**: their days, a line at a time. They read, correct and delete it;
  an agent reads it with `daybook.read`, if a person granted it by name.

## Who is told what

| | household | personal | `daybook.read` | the person |
|---|---|---|---|---|
| home or away | now | now | then | yes |
| a place they named | | now | then | yes |
| how they are moving | | now | then | yes |
| the song or game going on | | now | | yes |
| workouts, sleep, music and games | | | then | yes |
| a place not named | "away" | "away" | "somewhere unnamed" | on a map |
| a private place | "away" | "away" | "away" | its name, and on a map |
| coordinates | | | | yes |

- **No one else in the house reads a log.** Being cleared for `personal` is
  not being told where someone has been: a person's key, and their own
  assistant over MCP, reaches only their own.
- **An agent needs a rule naming it and `daybook.read`.** A wildcard, or a
  rule for every agent, does not open it
  (`requires_named_grant`, [SENTINEL.md](SENTINEL.md)), and the steward refers
  a petition for it to a person.
- Until they mark a place as home, nothing is said of home or away.
- hob looks no place up. A name is the person's own.
- Places and spans are stored at `intimate`, the log at `personal`. Request
  logs filter `spans`, `entry` and `place`.

## How a day is put together

`DaybookJob` runs as the phone reports, from the line before what changed, so
the same day comes out in whatever order it arrives.

| line | is |
|---|---|
| `stay` | five minutes within a hundred metres, at one of their places. The first at a new spot makes a nameless one |
| `trip` | from leaving one to arriving at the next, 150 m or more, and how: by the phone's motion sensor, else "walking" or "travelling" by speed |
| `gap` | fifteen minutes' silence that ended over a kilometre away. The phone may have been off, or on a plane |
| `workout`, `sleep` | as Apple Health has them, alongside the rest |
| `music` | songs with no more than fifteen minutes between them, named in `details` (the first hundred) |
| `game` | a game, for as long as Steam said it was being played |

A still phone says so in its last fix (`still`) and then nothing until it
leaves, so silence after that is staying.

A line the person corrects is theirs: nothing put together later overlaps it.
One they take out leaves its time blank. Deleting the whole log takes a fresh
passkey, and nothing from before then is put together again. The trail and the
log are separate: deleting one leaves the other, so delete both to be rid of a
day.

Presence lags by a few minutes: a phone reports every two while moving, and
takes four to be sure it is still. Fixes over an hour old say nothing of now.
What it said is ended when it is turned off, and nobody else's word is.

## What the phone reports

- Location, as ever. Record on the phone you carry and nowhere else: an iPad left
  at home would put you in two places.
- Motion: walking, running, cycling, driving. A week the first time.
- Workouts, with their distance, and sleep, two weeks back.
- A Focus, if the person adds Hob's filter to it in Settings: `availability`
  busy or do not disturb, at `personal`, while presence is on. iOS does not
  say which Focus.

## Music and games

A person links an account in the app, and hob asks the service itself, every
two minutes (`LastfmJob`, `SteamJob`); no phone is involved. What comes back
goes to the log and to presence, whichever is on. Unlinking stops it and ends
what presence said, and leaves the log.

| | Last.fm | Steam |
|---|---|---|
| hob's key | `LASTFM_API_KEY` ([make one](https://www.last.fm/api/account/create)) | `STEAM_API_KEY` ([make one](https://steamcommunity.com/dev/apikey)) |
| the account | recent listening not hidden | profile and game details public |
| the past | two weeks on linking, and whatever a phone scrobbles late | none: Steam says only what is being played now |
| times | when a song began; hob takes each to be four minutes long | within two minutes |

Both keys are the household's, and both the web and the jobs processes need
them. Without one, that service can't be linked. Each request sends the
service the account's name and nothing else of the person's.

A song is whatever was scrobbled, from any device. Taking a line of music or a
game out, or deleting the log, deletes the songs and games it was made of too,
and Last.fm is not asked for that time again: a song scrobbled late from before
then is not picked up.

## The surface

| | |
|---|---|
| `GET /v1/daybook?from=&to=` | `{ person, settings, home_known, entries }`, with places |
| `PATCH /v1/daybook` | `{ presence?, log?, lastfm?, steam? }`: the last two a name or a profile's address to link, or empty to unlink |
| `DELETE /v1/daybook?from=&to=` | for good. Needs a fresh passkey |
| `POST /v1/daybook/spans` | `{ person, kind: motion\|workout\|sleep, from, to, spans: [{ activity, from, to, distance? }] }`: all of that kind in that stretch, in place of what was there |
| `PATCH /v1/daybook/entries/:id` | `{ entry: { label?, activity?, from?, to? } }` |
| `DELETE /v1/daybook/entries/:id` | take a line out |
| `PATCH /v1/daybook/places/:id` | `{ place: { name?, home?, private?, radius? } }` |
| `daybook.read` | `{ person?, from?, to?, place?, activity?, kind?, limit? }` → entries newest first, minutes by place and activity. A week, or all of it when asked for a place or an activity |

## Not yet

The computers and browsing would be further kinds of span. Neither is
collected.
