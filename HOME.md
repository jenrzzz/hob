# home

Status: built 2026-12-29 on branch `home`, not yet deployed. Built: the `browser` display, the page at `/home`, every
board kind and widget, posts, the `waiting` and `agents` views, the three things a person can do from the page, and
the rake tasks. Not built: an editor for the layout, drag to rearrange, feeds (news, videos, markets), and a word to
agents in `display.list` that a browser display is large and in colour.

*The household's page in a browser: every board at once, and something to click.*

The house had a homepage, `home.q3e.dev`, a dynacat dashboard configured in a YAML file on cadance. It could show
what a template could fetch, and nothing hob knows without a token pasted into that file. This document replaces it
with a page hob serves itself: the calendar, the todos, the weather board, Grafana panels, what is waiting on a
person, and whatever Skipsy and the other agents put up, on a monitor or a laptop.

It is DISPLAY.md again with one difference. An e-ink screen shows one frame at a time, so its boards take turns. A
browser has room for everything and can be clicked, so:

- **A home is a display** of kind `browser`. It has a name, an owner, a realm and a rotation, and every `display.*`
  capability works on it as on a screen: `display.show` puts a post on it, `display.board.put` makes a board,
  `display.rotation.add` adds one to it. An agent that can use the desk TRMNL needs nothing new to use the desk home.
- **Its rotation is a layout.** Every slot whose window is open shows at once, in order, each board a panel. A
  slot's `when` and `until` still hide and end it (markets on weekdays, a trip's packing list until Friday).
  `seconds` means nothing here. `span` is how many of the page's four columns the panel covers.
- **Posts go above the layout.** A live `interrupt` post is a panel at the top, newest first, outlined, with who put
  it up and until when. A `rotate` post joins the end of the layout. Either can be taken down from the page.
- **Nobody pulls it and limner never draws it.** The sweep skips a browser display. An open page asks hob for its
  panels every 30 seconds and swaps only the ones that changed, so `appears_by` for a post is within a minute.

```
 agents ── display.show / display.board.put / display.rotation.add ──┐
 people ── hob:home:layout ──────────────────────────────────────────┤
                                                                     ▼
                                                  hob  (displays, boards, posts)
                                                                     │
 a signed-in person ── GET /home/<name> ─────────────────────────────┤  the page
                       GET /home/<name>/panels   every 30 s ─────────┤  panels, each with a digest
                       GET /home/<name>/sealed/<key> ────────────────┤  an agent's HTML, sandboxed
                       POST …/todos/complete · posts/:id/clear · requests/:id/decide
```

## What a panel is

| board | on the page |
|---|---|
| `widgets` | its widgets in a grid of the board's own `columns`; the panel is that many columns wide unless its slot says |
| `view` | one widget: `clock`, `calendar`, `todos`, and two only a browser shows, `waiting` and `agents` |
| `grafana` | the panel itself, live, in a frame (below) |
| `url` | the page in a frame, when its host is one the home may frame; otherwise a link |
| `html` | Markdown scrubbed into the page; HTML in a sealed frame (below) |
| `image` | the image |

Widgets are DISPLAY.md's, drawn for a screen with colour and a pointer. Each widget is one config and one reading
of hob's data, with a partial for e-ink (`displays/widgets/`) and one for the page (`home/widgets/`); the calendar's
days and month go further and share their structure (`displays/_dayplan`, `displays/_month`), so the page's calendar
is the e-ink one in the page's colours, with every event's details to hover over. `todos` has a circle beside each one that
marks it done. `chart` is the same drawing e-ink gets (`Displays::Chart`), scaled to its cell and turned over in the
dark. `clock` is kept by the page, so the server writes no time into a panel and a panel's HTML changes only when
what it shows does.

**`waiting`** lists the requests the sentinel is holding for a person, with Allow and Deny and a link to the
request's own page, which is where the arguments and the reviewer's notes are. **`agents`** is the newest posts on
the household board (`hob.board.post`). A board of either view is refused in any other display's rotation.

A board that cannot be read (a calendar backend down) leaves a line saying so in its panel, and the rest of the page
is drawn.

## Realms

Signing in says who is looking. The display's realm says what may be on the screen, and it is the lower of the two
that counts: a panel reads hob's data at the display's realm, or its board owner's ceiling, or the viewer's own
clearance, whichever is lowest (`Displays::Render.capped`, as an e-ink board is read). A `personal` home shows no
`intimate` todo to anyone, on a call or off it. A board above the home's realm is left out, and a post above it was
refused when it was made.

Any signed-in person may open any home by name; `/home` goes to their own, or the first there is.

What a person does from the page they do as themselves, at their own clearance: the three POSTs are the admin
pages' own actions (`Todos.complete`, `DisplayPost#clear!`, `Sentinel.decide!`) under the admin session and its CSRF
token.

## An agent's words do not run here

The page is hob's own and a person is signed in to it, so nothing an agent wrote is ever part of it as code:

- **Markdown** (a post, a `text` widget, an `html` board's `markdown`) is rendered and scrubbed to structure and
  emphasis by Rails' sanitizer.
- **HTML** is never put in the page. Its panel is a frame on `/home/<name>/sealed/<key>`, served with
  `Content-Security-Policy: sandbox allow-scripts` and no network, the same way an artifact's page is (ARTIFACTS.md):
  an origin of its own, no cookies, nothing fetched, inline script allowed so a chart can draw itself. hob adds a few
  lines that tell the page outside how tall the document is; the page takes that only from a frame it made. A sealed
  document is served only while the home shows it.
- **The page's own policy** runs one script, hob's, by nonce. It loads no picture but a `data:` one, so a scrubbed
  `<img>` cannot fetch. It frames only itself, Grafana, and the hosts `HOB_HOME_FRAMES` names.

This is where the page is richer than e-ink for an agent: on a TRMNL its HTML is photographed with no JavaScript,
and here the same post is a live document.

## Fast

The page is made from hob's own rows in a few milliseconds, except for two
things: the calendar and the todos are live calls to their backends, and
those take seconds. So the page never waits for them (`Home::Live`). It is
handed the last answer hob had, and when that is more than a minute old the
backend is asked again behind the page, on one thread, so the next look
(every 30 seconds) has the new one. A todo ticked off from the page leaves
the kept answers at once. Until a cell has been read a first time, after a
deploy, it says "Reading…" and the page looks again every second and a half.

An answer is kept under what was asked, the clearance it was asked at, and
the day, in the web container's cache (`Rails.cache`), which goes when the
container does. What a calendar or todos cell shows can therefore be up to
about a minute and a half behind the backend; an e-ink board's is not kept
this way.

## Grafana and other pages

A `grafana` board or widget is a `d-solo` frame on Grafana itself. hob holds no Grafana token for it and asks
Grafana nothing: the panel loads in the person's browser with the person's own Grafana session. That needs two
things outside hob:

- Grafana must allow being framed: `GF_SECURITY_ALLOW_EMBEDDING=true` (`infra/coolify/monitoring/compose.yml`).
- The home must be served from the same site as Grafana (`home.q3e.dev` beside `grafana.q3e.dev`), so the browser
  sends Grafana's session cookie into the frame. From another site the frame shows Grafana's sign-in page.

A frame takes `height` (pixels) from its board's config.

| env | |
|---|---|
| `HOB_GRAFANA_URL` | where Grafana is, as a browser reaches it (`https://grafana.q3e.dev`); unset, a Grafana panel says so |
| `HOB_HOME_FRAMES` | other hosts a `url` board may frame, separated by commas (`curator.amber.place`); https only |
| `HOB_HOME_URL` | the home's own address, when it has one (`https://home.q3e.dev`). On that host `/` goes to `/home`, and a sign-in begun there comes back there (`SignIn`): a session's cookie belongs to one host. The OIDC client must list `<HOB_HOME_URL>/auth/oidc/callback` as a callback |

## People

```sh
bin/rails "hob:home:create[desk-home,personal,jenner]"
bin/rails "hob:display:board[calendar,view,personal,jenner]" CONFIG='{"view":"calendar","days":2}'
bin/rails "hob:display:board[due,view,personal,jenner]" CONFIG='{"view":"todos","due_days":1}'
bin/rails "hob:display:board[waiting,view,household,jenner]" CONFIG='{"view":"waiting"}'
bin/rails "hob:display:board[agents,view,household,jenner]" CONFIG='{"view":"agents"}'
bin/rails "hob:display:board[cadance-cpu,grafana,household,jenner]" CONFIG='{"dashboard":"cadance","panel":4,"height":280}'
bin/rails "hob:display:board[briefing,url,personal,jenner]" CONFIG='{"url":"https://curator.amber.place/briefing/widget","height":420}'
bin/rails "hob:home:layout[desk-home]" \
  LAYOUT='["calendar","due",{"board":"weather-pattern","span":3},"waiting",{"board":"cadance-cpu","span":2},{"board":"briefing","span":2},"agents"]'
bin/rails hob:home:list
```

A layout entry is a board's name, or `{ board, span, when, until }`. The weather board (DISPLAY.md) is a widgets
board, so it goes on a home as it is.

## What was on the old page

| dynacat widget | here |
|---|---|
| calendar | the `calendar` view |
| due tasks (a template calling focusrelay with a token in the file) | the `todos` view, from hob's own todo backends |
| weather | the weather board |
| briefing (an iframe) | a `url` board, with `curator.amber.place` in `HOB_HOME_FRAMES` |
| reddit, videos, Plex, torrents, RSS, Hacker News, lobsters, markets | not carried over |

## Open questions

1. **Feeds.** Nothing here reads a feed. feedcurator already picks what is worth reading; a `feed` widget over its
   output would be the way back for news, if it is missed.
2. **A layout editor.** The layout is set by a rake task. Drag to rearrange, and a form to add a board, belong on
   the page.
3. **Telling agents.** `display.list` now gives each display a `palette`, and a home's is `colour`, with a line
   saying HTML there is a live page. Nothing yet tells an agent how wide a panel is on the page.
4. **Columns of unequal height.** Panels sit in a grid, so a short panel beside a tall one leaves a gap under it.
   dynacat stacked independent columns; a slot could name a column instead of a span.
5. **Grafana's theme** follows the person's Grafana preference, not the page's light or dark.
