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
| the app in front, and on which computer | | now | then | yes |
| workouts, sleep, music and games | | | then | yes |
| the sites they visited | | | | yes |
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
- Places, spans and lines of browsing are stored at `intimate`, the rest of
  the log at `personal`. Request logs filter `spans`, `entry`, `place` and
  `visits`.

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
| `computer` | time at one computer, with no more than fifteen minutes away from it, and the minutes in each app in `details` |
| `browsing` | visits in one browser with no more than fifteen minutes between them, and the sites in `details` (fifty, most visited first) |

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

## Computers

A person adds a computer in the app, which gives a one-time code and a line to
run there. The helper it installs ([clients/desk](clients/desk/README.md))
looks every five seconds and reports every minute:

- **the name of the app in front**, and nothing in it: no window title, page,
  file, keystroke or picture;
- **that no one is there**, by not reporting: five minutes without a key or
  the mouse, or a locked screen. So time at a computer can run up to five
  minutes long, a film watched without touching anything stops counting, and a
  game played with a controller counts only through Steam.

A code is good once, for fifteen minutes. The token it buys reports, and does
nothing else: it reads none of the log and is no hob key. While neither
presence nor the log is on, the helper is told so and sends no app. With only
presence on, nothing is stored but the present.

**Brave is never recorded**, nor its history read. The helper does not send it, hob drops it if
something did, and no setting changes that. A person can name others
(`hidden_apps`): the computer is told not to send them, and what was recorded
of them is deleted, corrected lines included. Time in any of these is as if no
one was there; nothing says there was something to hide.

Taking a line out, or deleting the log, deletes the reports it was made of.
Input from a JetKVM is not a person at the desk, so an agent on a console
([KVM.md](KVM.md)) is not taken for one. An employer's computer is not to be
added: the log would hold their business.

## Browsing

A switch of its own, off until the person turns it on, and nothing without the
log. The helper then reads the browser's own history every ten minutes and
sends **a site's name and the minute**: `example.com`, 20:05. Never an address, a
title or a search. It starts from when it was turned on, not the past.

| | Firefox, on Windows | Safari, on a Mac |
|---|---|---|
| read by | the helper itself | an app of its own, *Hob Browsing*, installed with `sh -s browsing` |
| needs | nothing | Full Disk Access, which the person gives that app and nothing else |
| covers | that computer, every profile | that Mac, and with Safari on in iCloud their iPhone and iPad |

- **No agent reads it.** `daybook.read` leaves browsing out whoever asks, a
  person's own assistant included, and presence says nothing of it.
- Private windows leave no history, so nothing of them is known.
- Each time, the helper sends the whole of the last week, in place of what it
  said before. So a phone's visits that reach the Mac late are caught, and
  what the person deletes in the browser within the week goes from hob too.
- `hidden_sites` are never kept, nor any site under them. The helper is told not
  to send them, and what was kept of them is deleted, corrected lines included.
- One Mac is enough for Safari. A second would say the same again, as lines of
  its own.

## The surface

| | |
|---|---|
| `GET /v1/daybook?from=&to=` | `{ person, settings, home_known, entries }`, with places |
| `PATCH /v1/daybook` | `{ presence?, log?, lastfm?, steam?, hidden_apps?, browsing?, hidden_sites? }`: `lastfm` and `steam` a name or a profile's address to link, or empty to unlink; `hidden_apps` and `hidden_sites` the whole list |
| `DELETE /v1/daybook?from=&to=` | for good. Needs a fresh passkey |
| `POST /v1/daybook/spans` | `{ person, kind: motion\|workout\|sleep, from, to, spans: [{ activity, from, to, distance? }] }`: all of that kind in that stretch, in place of what was there |
| `PATCH /v1/daybook/entries/:id` | `{ entry: { label?, activity?, from?, to? } }` |
| `DELETE /v1/daybook/entries/:id` | take a line out |
| `PATCH /v1/daybook/places/:id` | `{ place: { name?, home?, private?, radius? } }` |
| `POST /v1/computers` | `{ code, expires_at }` |
| `DELETE /v1/computers/:id` | its token stops working; what it reported stays |
| `POST /v1/computers/pair` | `{ code, name, platform: windows\|macos }` → `{ token, name }`. One of the same name is replaced |
| `POST /v1/computers/report` | by that token: `{ from, to, spans: [{ activity, from, to }], front }`, in place of what was said of that time, or `{}` → `{ wanted, hidden, browsing: { from, hidden } or null }` |
| `POST /v1/computers/browsing` | by that token: `{ browser: firefox\|safari, from, to, visits: [{ site, at }] }`, all of them, in place of what was said of that time → `{ kept }` |
| `daybook.read` | `{ person?, from?, to?, place?, activity?, kind?, limit? }` → entries newest first, minutes by place and activity. A week, or all of it when asked for a place or an activity |
