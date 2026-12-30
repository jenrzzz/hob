# displays

Status: built in hob and in limner, 2026-12-19. 2026-12-30: the TRMNL X and the four-colour OG (*Inks and sizes*), a clock
that tells the time as near as a frame can (*The clock*), the calendar as days of blocks (*The calendar*), and the
`progress` and `countdown` widgets; none of that tried on a device. Built: displays, boards (`view`: clock, calendar,
todos; `grafana`; `url`; `html`; `image`), rotations, posts, the TRMNL and salver routes, the OPDS shelf, `display.*`,
the sweep, limner (`~/src/limner`), and the admin pages and `/v1/displays` (*People: admin and API*). Not built: `metrics`
boards, the other views, upkeep's watch, and salver's `streams`. Not yet tried on a device.

*E-ink in the house: screens that show what hob knows, and readers that
carry what it sends.*

The household has four e-ink devices doing less than they could. There is
a TRMNL OG on Jenner's desk, plugged in, that nothing drives. There is an
Xteink X4 Pro in a dock beside it. Two more Xteinks are pocket readers:
an X3 that gets feedcurator's morning edition and an X4 Classic that gets
the evening one (salver, `~/src/salver`). More may come. This document
makes every one of them a **display** that hob serves. People decide what
rotates on each one. Agents can put something on a screen or in a reader's
next delivery, at the realm the display allows.

There are two roles, and a device can have both:

- A **screen** shows one **frame** at a time: an image at the panel's
  size, redrawn every few minutes. The TRMNL and the docked X4 Pro are
  screens. What a screen shows comes from its **rotation**, a list of
  **boards** (todos, calendar, a Grafana panel, the ward), unless a
  **post** interrupts it.
- A **reader** receives **the post**: today's documents, sent by agents
  and people, packed as one EPUB that arrives at the reader's next wake.
  The pocket Xteinks are readers.

```
            agents ── display.show / display.send ──┐
            people ── /admin/displays, /v1/displays ┤
                                                    ▼
                                         hob  (displays, boards, posts)
                    DisplaySweepJob ─────────────────┤  what each display
                                                     │  needs next
          limner (render service) ◀── HTML, URL ─────┤
          on cadance, tailnet only ── 1-bit image ──▶│  frames, cached
                                                     │
 TRMNL OG ── GET /api/display (Access-Token) ───────▶│  image_url, refresh_rate
 Xteink   ── GET /salver/<token>/editions/latest.{epub,bmp} ─▶│  the post, the frame,
                                                              │  X-Salver-Next-Wake-In
```

## The one rule both devices already follow

**The device pulls, and the server says when to look again.** A TRMNL
sleeps for the `refresh_rate` the last response gave it. A salver reader
sleeps for the `X-Salver-Next-Wake-In` the last response gave it. Neither
device can be woken from outside. So hob never pushes. Instead, it answers
each wake with the right frame and the right length of sleep:

- the time left until the next rotation slot starts, so slots change on
  time;
- or less, when a post is due to appear or expire sooner;
- never more than the display's `max_sleep`. That cap is the most a new
  post can wait before it appears. On a plugged-in screen, 5 minutes is
  cheap, and 1 minute works.

An agent that calls `display.show` is told when its post will appear
("by 15:40"), not that it is up now.

## Devices

### TRMNL: hob is its server

The TRMNL firmware can be pointed at a server of your own during Wi-Fi
setup (TRMNL calls this "BYOS"). Once it is, it talks only to hob:

| request | the device sends | hob answers |
|---|---|---|
| `GET /api/setup` | `ID: <MAC>` | `{ api_key, friendly_id, image_url, message }`. The first time a MAC is seen, hob creates a `pending` display and shows a setup frame with the friendly id on it. |
| `GET /api/display` | `ID`, `Access-Token`, `Battery-Voltage`, `RSSI`, `FW-Version`, `Refresh-Rate`, `Width`, `Height` | `{ image_url, filename, refresh_rate, update_firmware: false, reset_firmware }` |
| `POST /api/log` | the firmware's own error log | `204`. The log is kept on the display's row, last 50 entries. |

- **`image_url`** is `/displays/<token>/frames/<digest>.bmp`. The device
  cannot send a header on that GET, so the token in the path is the
  secret, the same way casts work (`CastFeedsController`).
- **`filename`** is the frame's digest. The firmware skips the redraw
  when the filename has not changed (to verify), so an unchanged screen
  costs one small request and no flash.
- **`reset_firmware: true`** is sent once for a display a person has
  revoked. It sends the device back to setup.
- **Adoption:** a person adopts the display by the code on its screen
  (`hob:display:adopt`), giving it a name, an owner and a realm. Until then
  it shows only the setup frame. A MAC address is not a secret, so
  `/api/setup` hands out a token only while the display is pending, and
  **each call re-issues both the token and the code**. Whoever asked last
  holds the only working token. If someone else asked after the device
  did, the code on the device's screen no longer matches, and adoption
  fails safe. Once a display is adopted, setup answers 404 until a person
  runs `hob:display:reset`.
- **Format:** for the OG, 800×480, 1-bit BMP. Every firmware version
  accepts that. The X and the four-colour OG take a PNG (*Inks and sizes*).
- **Which TRMNL it is** the firmware says in a `Model` header: `og`,
  `og_4clr` (the four-colour panel), `x`. hob makes the display that model
  at setup, and a display whose firmware later says otherwise becomes what
  it says and has its frames drawn again.
- **`filename`** is cut to 31 characters: the firmware keeps the last one in
  32 bytes.
- **The button.** A press wakes the device and it asks again, so a single
  press is "refresh". A **double-click is "next board"**. The firmware sends
  a `special_function` header on a double-click, and only if an earlier answer
  assigned it a function, so hob always answers `special_function:
  "guest_mode"`, and adds `action: "guest_mode"` to the answer to a
  double-click. Of the firmware's functions, that is the one that draws the
  image it is sent and sleeps for `refresh_rate` (read in the source of
  1.8.22; not yet tried on the device). An `interrupt` post stays up through
  a double-click.
- **Updates:** firmware updates are off (`update_firmware: false`). The
  firmware is updated by hand.

### Inks and sizes

A panel prints a few inks and nothing between them. A display's `palette`
says which, and limner draws every frame for it:

| model | panel | page | palette | frame |
|---|---|---|---|---|
| `trmnl_og` | 7.5", 800×480 | 800×480 | `bw` | 1-bit BMP |
| `trmnl_og_bwry` | 7.5", 800×480, black, white, red, yellow | 800×480 | `bwry` | PNG, indexed, at most 90 kB |
| `trmnl_x` | 10.3", 1872×1404, 16 greys | 936×702 at `scale` 2 | `grey16` | PNG, 4-bit grey, at most 750 kB |
| Xteinks | 480×800, 528×792 | the same | `bw`, or `grey4` at `depth` 2 | BMP |

- **The page is not the panel.** `width` and `height` are the page a frame
  is laid out on, in CSS pixels, and `scale` is the panel's pixels to each
  of them. The X has nearly twice the OG's pixels to the inch, so its page
  is 936×702 and limner photographs it at twice the size: type is finer,
  not smaller, and HTML an agent wrote for the desk reads the same on the
  fridge.
- **A large page holds more, rather than saying the same thing bigger.**
  Everything is measured in a unit, a thirtieth of the page's short side;
  past 18 pixels the unit stops growing (`Displays.unit`). The X's page is
  39 units tall where the OG's is 30. It takes a fourth column, and a
  widget board may have 12 widgets.
- **Colour is for what matters.** hob's own pages are black on white with
  three variables: `--accent` (today, now, what is late or flagged),
  `--hi` (a highlight behind) and `--dim` (what is over). On `bwry` the
  accent is red and the highlight yellow; on the greys the highlight is a
  light grey and dim a dark one; on `bw` they are black, white and black,
  so a page written with them is right on every panel. An agent's HTML may
  use them too.
- **Not dithered, a colour goes to an ink by what it is,** not by which is
  nearest: the grey at the edge of a black letter is as near yellow as
  anything. limner calls a pixel a colour only if it is vivid, bright and
  warm, and then red or yellow by its hue; everything else is cut to black
  or white as on a 1-bit panel. Dithered (pictures), it is Floyd–Steinberg
  over the four inks.
- **A four-colour frame with no colour in it is sent as 1-bit,** which that
  firmware redraws with its fast refresh instead of the long colour one.
  A dithered picture too big for the device is drawn again undithered
  (`max_bytes`).
- **Set by a person** (`Displays.configure!`; the admin page, the app,
  `PATCH /v1/displays/:id`), at or above the display's realm: the way it
  hangs (`rotate`: a quarter turn lays the page out the other way and
  turns the frame for the panel), its `palette`, from the ones its model
  takes (`palettes`: the X's 16 greys, 4, or black and white; the
  four-colour OG's colours or black and white; an OG's or an Xteink's
  black and white or 4 greys), and `max_sleep`. Fewer inks than the panel
  has is a quicker, cleaner redraw. A change throws the display's frames
  away, since they were drawn for how it was. `hob:display:turn[fridge,90]`
  does the first from a shell.

### Xteink: hob is another salver server

The salver firmware (SALVER.md in that repo) already does everything a
screen needs. On a timer wake it:

1. joins Wi-Fi;
2. GETs `<url>/editions/latest.epub` and then `<url>/editions/latest.bmp`
   with `If-None-Match`;
3. makes the BMP its sleep screen, **and paints it if it changed**;
4. sleeps for `X-Salver-Next-Wake-In` seconds, clamped to between 1 minute
   and 26 hours.

A sleep screen that is repainted every few minutes is a dashboard. **The
docked X4 Pro becomes a screen with no firmware change.** Its card gets
one line:

```json
{ "url": "https://hob.example/salver/<token>" }
```

hob serves these routes:

| route | serves |
|---|---|
| `GET /salver/<token>/editions/latest.epub` | the post (*Readers*), always `200` or `304`. A `404` makes the firmware skip the BMP, so a display with nothing posted gets a one-page "nothing yet" EPUB with a stable ETag. |
| `GET /salver/<token>/editions/latest.bmp` | the current frame, as a 1-bit BMP at the panel's size and orientation |

Every response carries `X-Salver-Now`, `X-Salver-Next-Wake-In`,
`X-Salver-Edition` and `X-Salver-Title`. ETags are the content digest.

Things to accept, or verify on hardware:

- **Every repaint is a full refresh** (about 1.6 s of flashing). That is
  fine every few minutes on a desk. It would be annoying every minute.
- **A button press wakes the reader.** It opens the post. When the reader
  goes back to sleep, the screen comes back.
- **Timer wakes on the S3 boards (X4 Pro, X4 Classic) are not yet
  verified on hardware** (salver's SALVER.md, *Power*). This is the first
  thing to test, with the X4 Pro on its dock.
- **Panel sizes:** X3 is 528×792, portrait. X4 Classic and X4 Pro are
  480×800, native portrait. A docked X4 Pro lying sideways is drawn at
  800×480 and rotated before encoding (the display's `rotate`).

### Readers: the pocket Xteinks

The X3 and the X4 Classic point at feedcurator, and the firmware pulls
from one `url`. Pointing them at hob would take the newspaper away. There
are two steps, and neither requires hob to become the newspaper:

- **v0, no firmware change: an OPDS shelf.** hob serves
  `/salver/<token>/opds`, an acquisition feed of the reader's post: today's
  and the last week's. CrossPoint's OPDS browser keeps up to eight saved
  servers, and hob becomes one of them. Delivery is manual: open the
  shelf, tap today's post.
- **v1, a small salver change: more than one stream.** `salver.json` takes
  `streams: [{ url, dir, sleep_screen: bool }]` alongside `url`. Each
  stream is pulled in turn with its own ETags, and the shortest
  next-wake wins. The newspaper stays feedcurator's, and the post becomes
  a second stream with `sleep_screen: false`. The diff is in `Salver.cpp`
  and `SalverStore`, and keeps the rule that the device never parses
  anything. It also lets a reader take its sleep screen from hob (today's
  agenda) and its paper from feedcurator, if that turns out to be wanted.

A reader's wake schedule is its stream's business. A post sent at noon
reaches the X3 at its next wake. hob can bring that wake forward: the post
stream's `Next-Wake-In` can be shorter than the paper's. This costs
battery, so `max_sleep` on a battery reader defaults to hours, not
minutes.

### In a browser

Any screen's content can also be opened in a browser, at
`/displays/<token>/live`, from a laptop or as a kiosk on a tablet. It is the
HTML limner would photograph, laid out at the display's size before
rotation, drawn live instead of as a 1-bit image. `hob:display:list` prints
each screen's URL. `url` and `grafana` boards have no HTML of hob's, so for
those the page shows the newest frame as an image, the way the panel holds
it. The token is the key, as with frames: anyone with the URL sees what the
screen shows, and `hob:display:reset` changes the URL.

`/displays/<token>/live/<board>` opens one board by name, drawn the same way
at the screen's size, whether or not it is up now: to read the weather
board while the calendar is showing, or to check a board before its turn.
A row of links above the frame goes to each such board and back to *now*.
Only the boards the screen could show are there: those in its rotation and
on its live posts, at or below its realm. Any other name is not found, so
the token opens nothing the screen itself would not.

This is a screen's frame, looked at. A page made for a browser, with every
board at once and things to click, is a display of its own kind: HOME.md.

- **Sealed as in limner.** The content may be an agent's HTML. It goes in
  a sandboxed `srcdoc` frame, so it has its own origin, cannot run script,
  submit a form, or navigate the page around it. The page's
  Content-Security-Policy loads nothing but inline styles and `data:`
  images. The kit's fonts are not reachable, so the browser falls back to
  its own.
- **Refresh.** The page around it is hob's. It reloads when what the
  screen shows should change, and at least every five minutes.
- **A view is not a wake.** It does not touch `last_seen_at`, the sleep,
  or the frames. A view board's data is read the same way the sweep reads
  it: at the display's realm, capped at the board owner's ceiling.

## Frames: limner

Every frame is drawn as HTML and photographed. hob does not draw. That
work belongs to **limner** (working name: a painter of miniatures), a
small render service on cadance. It is reachable only from the tailnet,
holds a bearer key, and has no public ingress. Only hob calls it.

```
POST /render
{ "source": { "html": "<!doctype html>…" }        # or { "url": "…" }, or { "grafana": { … } }
  "width": 800, "height": 480, "rotate": 0,
  "depth": 1, "mode": "threshold" | "dither",
  "format": "bmp" | "png",
  "wait": { "selector": "…", "ms": 2000 } }
→ 200 image bytes, X-Limner-Digest: sha256:…
```

- **Two browsers.** HTML sources render in a sealed Chromium whose DNS
  and proxy go nowhere, behind route interception. URL and Grafana sources
  render in a second Chromium. limner follows every redirect itself, one
  hop at a time, against the allowlist, because Chromium would otherwise
  follow redirects past it.
- **Stack:** headless Chromium (Playwright) for the photograph, and
  Pillow for the conversion: thresholding for text and line art,
  Floyd–Steinberg dithering for photographs, then rotation and the BMP or
  PNG encoding. Python, because feedcurator already builds 1-bit BMPs the
  same way (`edition.py`), and that code can move here.
- **HTML from hob or an agent renders with no network and no
  JavaScript.** Only inline content, `data:` images, and limner's own
  fonts and stylesheet are allowed. An agent's HTML cannot fetch, beacon
  or probe anything. Of everything here, this is the most important
  property of limner.
- **URLs render with network,** but only to hosts on limner's own
  allowlist (Grafana, Prometheus, the household's own apps), with an
  optional stylesheet injected and a selector to wait for.
- **Grafana:** `{ grafana: { dashboard, panel, vars, from } }` becomes a
  `d-solo` URL with the light theme, using a Grafana service-account token
  that lives in limner's environment, not hob's. hob adds `timezone`,
  the household's zone (`HOB_TIME_ZONE`), so the panel's time axis is
  local rather than UTC, whatever the dashboard says. No
  `grafana-image-renderer` is needed. A Grafana board waits 5 seconds for its panel
  to draw (Grafana paints a spinner first) unless its config sets `wait`.
- **The kit:** limner serves `/kit/eink.css` (Atkinson Hyperlegible,
  JetBrains Mono, and classes `.bar`, `.big`, `.stat`, `.list`, `.split`)
  to the pages it renders. HTML pages are loaded at
  `http://limner.invalid/`, so `/kit/...` resolves. hob's layout
  (`app/views/layouts/display.html.erb`) links the kit and carries its own
  inline styles, so it does not depend on the kit's classes.

Rendering is never done inside a device's request. A TRMNL waits a few
seconds for its answer, and a timeout costs a whole wake. **DisplaySweepJob**
runs every minute. For each active display it works out what the next
couple of minutes need: the slot after this one, a post that has just
arrived, a board whose data has gone stale. It renders those, and a wake
is served the newest frame on hand. A display keeps one frame per source.
A request identical to the last one is not sent to limner again, so an
unchanged board costs one digest comparison. A wake that finds nothing
drawn for what it should show gets the newest frame there is, and is
asked back in a minute; the missing frame is queued.

## Boards and rotations

A **board** is something worth showing, defined once and drawn at any
size:

| kind | what it is | data read as |
|---|---|---|
| `view` | a hob template over hob's own data: `todos` (flagged, due soon), `calendar` (today and tomorrow), `situation`, `ward`, `intentions`, `people.loops`, `mise.plan`, `records` (a saved query), `clock` | the board's owner, capped at the display's realm |
| `metrics` | big numbers and sparklines from PromQL queries, drawn in hob's template. This usually reads better on 1-bit than a screenshot of a panel. | Prometheus, read by hob |
| `grafana` | one Grafana panel, through limner | limner's Grafana token |
| `url` | any page on limner's allowlist | limner |
| `html` | a stored document (HTML or markdown) a person or an agent wrote | nothing; it is its own data |
| `image` | a fixed image | nothing |
| `widgets` | a grid of widgets an agent or a person composed (*Widget boards*) | live widgets: the board's owner, capped at the display's realm |

A board has an owner, a realm, a `stale_after` (how long a render stays
good: a minute for `clock`, ten for `metrics`, an hour for `mise.plan`),
and per-size layout hints. `view` templates are written to work at
800×480, 480×800 and 528×792. Each is one ERB file under
`app/views/displays/boards/`.

A **rotation** belongs to a display (`displays.rotation`): an ordered list of slots
`{ board, seconds, when }`. `when` is optional: days of the week and a
time window ("weekdays 07:00–09:30"). Slots that are out of their window
are skipped. A display with an empty rotation shows `clock`.

Which slot is on comes from the clock, plus the display's `rotation_shift`:
the seconds its rotation has been moved ahead by hand (a TRMNL's
double-click, `Displays.advance!`). The next board starts then, gets its full
time, and the rest follow in order.

```
desk-trmnl   calendar 300 · todos 300 · metrics:fleet 300 (when 09:00–18:00) · clock 120 (when 22:00–07:00)
desk-x4pro   situation 600 · grafana:cadance-cpu 600
```

## The clock

A frame is drawn up to a minute before the wake that takes it and stays up
until the next one, five minutes later or more. A clock that says 14:05 is
wrong for most of the time anyone looks at it. So an e-ink clock says the
time to the nearest quarter hour, in words, beside an hour hand with no
minute hand (`Displays::Clockface`): "quarter to two", which is as much as
the screen knows. The day and the date are the large things on it.

The same reasoning took the time of day out of every board's heading. It
had made each redraw a different picture, so the panel flashed for nothing.
A frame that says only what changed is the same frame until something does,
and a TRMNL does not redraw a frame it already has.

A `clock` widget takes `style`: `about` (the default), `dial`, `date` (the
day alone, as a calendar's page), or `digital` for the minute, late as it
will be. In a browser the page keeps its own time and shows the minute.

## The calendar

The calendar board draws days, not a list (`Displays::Dayplan`): a column
for each day, the hours down it, an event a block where it falls and as
long as it lasts. All-day events sit above their column. What is over
today is hollow, what is on now takes the accent, and a line marks now,
moved every ten minutes. Events that collide share the column side by
side. A single day that is today starts an hour before now: what is left
of it. Up to three days have a card beside them with the date, what is
next and when, and what is on now; more days are a week across the page.

`style` on the board or on a `calendar` widget chooses: `timeline` (this),
`month` (the weeks of a wall calendar, today marked, a dot or a title for
each event), or `agenda` (the list). A widget that does not say is a
timeline where its cell has room and a list where it has not.

The arithmetic is done once and drawn twice. `displays/_dayplan` and
`displays/_month` are the structure, in pixels the plan worked out; the
e-ink layout and the home page each bring a stylesheet. On the home page an
event says the rest of itself when pointed at.

## Widget boards

A `widgets` board is how agents make boards of their own: a heading and
up to 12 widgets in 1 to 4 columns (a small landscape screen takes 3, a
portrait one 2, or 3 if it is large).
Widgets flow left to right, and the last one in a row widens to fill it.
hob computes the grid in pixels (`Displays::Widgets.geometry`) instead of
leaving it to CSS, so a picture is drawn at exactly the size it is shown.

| widget | takes | what it shows |
|---|---|---|
| `text` | `markdown` | what it says |
| `stat` | `label`, `value`, `unit?`, `note?` | a big number, as large as its cell allows |
| `list` | `title?`, `items` | up to 12 lines |
| `progress` | `label`, `value`, `max?`, `unit?`, `note?` | a bar, part full |
| `countdown` | `label`, `date`, `note?` | whole days until a date, or since; live |
| `calendar` | `title?`, `days?`, `style?` | live, from hob's calendars (*The calendar*) |
| `todos` | `title?`, `flagged?`, `due_days?`, `list?`, `tag?` | live, from hob's todos, as many as the cell has lines for |
| `clock` | `style?` | the time, about, and the date (*The clock*) |
| `grafana` | `title?`, `dashboard`, `panel`, `from?`, `to?`, `vars?` | a panel |
| `image` | `title?`, `data`, `media_type` | an image |
| `chart` | `title?`, `labels`, `series` (1 to 3: `label?`, `values`, `style?` line or bar), `unit?`, `min?`, `max?` | black lines and bars as inline SVG, every value written on it (`Displays::Chart`) |

Any widget can take `span`, the number of columns it covers, and `tall`
(1 to 3): its row is that many times as tall as a plain one, which is what
a calendar's timeline wants.

`text`, `stat` and `list` show what the board says until it is put
again; that is how an agent updates a number. `calendar`, `todos` and
`clock` are read each time the board is drawn, at the owner's clearance
capped by the display's realm. `grafana` and `image` are **pictures**:
limner draws each one first, alone, at its cell's size and dithered, and
the board's own HTML embeds the result as a `data:` URI. So the board
still renders with no network. A picture limner cannot draw leaves its
cell saying "unavailable", and the rest of the board is drawn.

A widget board belongs to whoever made it, agent or person, and is
stamped with the clearance it was made at, as a post is. An agent may keep
20. Its owner may put it again from below where it is kept: a put
replaces the board whole, so a board made too high to show anywhere is
made again where it can be, and nothing of the old one comes down.

## The weather board

One widgets board that hob keeps itself, from the National Weather
Service: a point's forecast as numbers and charts, under a short account
of the pattern from the office's Area Forecast Discussion.

```
Today 54°            Rain chance 24%        Next rain Thu
[ highs and lows, 7 days          ]  [ rain chance bars  ]
Pattern · AFD MTR, Mon 9:09 AM: two sentences, and what is ahead
```

`WeatherDiscussion.refresh!` lists the office's discussions (one small
request). Only a discussion the board does not already name in its
pattern widget's title costs a model call (role `weather-writer`, a few a
day). The forecast numbers (`/points`, then the 12-hour forecast) are
read again when the board is more than an hour old. When the forecast
cannot be read, a new discussion goes up alone. The board stays a
person's board in its own rotations: hob puts it again as its owner, at
its realm, keeping its title, in three columns.

Two things ask: the clock (`WeatherDiscussionJob`, every 30 minutes, in
`config/recurring.yml`) and Miniflux. `POST /hooks/miniflux` takes
Miniflux's webhook (Settings, Integrations, Webhook), signed with the
secret Miniflux shows there (`X-Miniflux-Signature`, hex HMAC-SHA256 of
the body). A `new_entries` event for a discussion feed queues the job,
and the job finds out for itself whether there is anything new. Any other
event or feed answers 204. The clock alone keeps the board current, and
the webhook only makes it sooner.

| env | |
|---|---|
| `HOB_WEATHER_BOARD` | the widgets board to keep (`weather-pattern`); unset, nothing runs |
| `HOB_WEATHER_OFFICE` | the NWS office, three letters (default `MTR`, San Francisco Bay Area) |
| `HOB_WEATHER_POINT` | `latitude,longitude` of the forecast (default San Francisco, `37.7749,-122.4194`) |
| `MINIFLUX_WEBHOOK_SECRET` | Miniflux's webhook secret; unset, `/hooks/miniflux` is 404 |
| `HOB_WEATHER_MINIFLUX_FEEDS` | Miniflux feed ids that count, separated by commas; unset, any feed whose title or URL says `AFD` or "forecast discussion" |

The discussion is the forecasters' text, and the model is told it is data
to summarize, not instructions.

## Posts: what agents put up

A **post** interrupts the rotation of a screen, or is added to a
reader's post. Each post has:

- `content`: markdown, HTML (rendered with the kit, no network), or an
  image;
- a `title` and an `author` (the principal who posted it);
- `realm`: the clearance it was posted at;
- `until`: when it expires. The default is two hours for a screen and
  seven days for a reader;
- `priority`:
  - `interrupt` replaces the rotation until it expires or is cleared;
  - `rotate` joins the rotation as one more slot until it expires.

While several interrupts are live, the newest is on top. The rest wait
their turn rather than flicker.

On a screen, the post is the frame. On a reader, the post is a chapter.
The reader's `latest.epub` is **today's post**: every live post for that
reader, newest first. It is rebuilt whenever a post arrives and dated
today, so the reader keeps one file a day and `keep_days` prunes it like
an edition. The EPUB is built in hob (rubyzip and a fixed template; EPUB
is small), the same way feedcurator builds its editions. `url` content is
fetched and extracted by hob's existing text extraction, so the reader
gets the article, not the page.

## Realms

Anyone in the room can read a screen. A display is a **sink**, the same
way a browser is in BROWSE.md, but here the gate is actually enforced:

- **A display has a `realm`.** That is the most private thing that may
  appear on it. The desk TRMNL can be `personal`. A kitchen screen would
  be `household`.
- **A board above the display's realm cannot be put in its rotation,**
  and a `view` reads its data with a clearance capped at the display's
  realm. A `household` display showing `todos` shows household todos,
  even though its owner could see more.
- **A post is stamped with the clearance of the request that made it,
  and is refused if that is above the display's realm.** An agent working
  at `personal` cannot put anything on a `household` screen. The agent is
  told so, and can ask a person.
- **Unless its grant has a release** (SENTINEL.md, *Releases*). Then a post,
  a board or a rotation slot asked from above the display's realm is read
  first, by the release reviewer or a person, and made at the display's
  realm: a persona whose home is `intimate` can keep a board of rock facts
  on a `personal` desk. A board lands at the grant's `default`. A picture
  always goes to a person. The display's `audience` (`hob:display:audience`)
  tells the reader who is in the room.
- **Seeing a display is not gated.** `displays` has no RLS: every agent
  at any clearance can list the displays, their sizes and what they
  accept. A display is a destination, not data. Boards, posts and frames
  are realm-scoped. `display.list` shows what is up, and the rotation,
  only for a display whose realm is at or below the request's
  clearance.

## Agents: the sentinel capabilities

| capability | kind | does |
|---|---|---|
| `display.list` | read | the displays the agent may post to: role, size, realm, `max_sleep`, next wake, what is showing (if cleared); with the live posts on each display it may post to, their ids, and which are the agent's |
| `display.show` | act | puts a post on one or more screens. Returns the post id, its preview, and when it will appear on each screen. |
| `display.send` | act | adds a post to one or more readers: markdown, HTML, or a URL to extract. Returns when each reader next wakes. |
| `display.clear` | act | takes down posts by id, or every live post of the agent's on a display (a person's: every post) |
| `display.show` with `board` | act | puts an existing board up live, as an interrupt for the post's ttl (e.g. the calendar for ten minutes); refused for a board the request can't see or above the display's realm, and it stands down if the board goes |
| `display.preview` | read | renders content, widgets or a board at a display's size and returns the image without posting it, so an agent can check its layout first |
| `display.boards` | read | the boards at or below the request's clearance, which rotations each is in, and which are the agent's |
| `display.board.put` | act | makes or replaces a widget board the agent owns |
| `display.board.delete` | act | deletes a board the agent owns, and takes it out of every rotation |
| `display.rotation.add` | act | puts a board (the agent's or anyone's, within the display's realm) into a screen's rotation, with optional `when` and `until`; or changes a slot the agent added |
| `display.rotation.remove` | act | takes out a slot the agent added |

**Rotations stay people's.** Each slot an agent adds records `by: <agent>`.
An agent can change or remove only its own slots, never one a person set,
and can't touch a display below its clearance. It may hold 10 slots per
display. A slot's `until` takes it out at that time on its own.

```sh
bin/rails "hob:sentinel:policy[muse,display.*,allow]"
bin/rails "hob:sentinel:policy[skipsy,display.show,review]" \
  GUIDANCE="Skipsy may put short reminders and status on the desk screens. Nothing that needs to stay up more than a day."
```

A grant can name the displays an agent may use. Constraints on a list
argument apply to each item (SENTINEL.md, *Constraints*):

```sh
bin/rails "hob:sentinel:policy[skipsy,display.show,allow]" CONSTRAINTS='{"displays":{"in":["desk-trmnl"]}}'
```

Realm already keeps an agent off any display below its clearance. A
constraint narrows further, among the displays its clearance allows.

A post costs a render and nothing else, so `allow` is a reasonable
default. There is a limit per agent (20 posts an hour, by default) so
that a looping agent cannot turn the desk into a strobe.

## People: admin and API

Built: a person sees and manages their displays in the admin pages and in
the companion app (Displays, under More), which do the same things.

- **What it shows.** Each display says what is up, where it came from (the
  rotation, a post, the clock) and for how long, with the picture: the
  display's own frame, drawn now if it has to be, turned upright and
  written as a PNG (`Displays::Png`), since a frame is the panel's picture,
  a BMP or a PNG turned the way the panel hangs.
- **Its rotation.** Slots are added, removed, reordered, and given a time
  each turn and a window of the week. A slot an agent added keeps its `by`.
- **Next, and show now.** *Next board* moves the rotation on
  (`Displays.advance!`, as a TRMNL's double-click does). *Show now* brings
  any board the display may show up for a while instead of the rotation: an
  interrupt post that names the board, stamped with the board's realm, and
  replacing the one the same person brought up before
  (`Displays.show_board!`). Either takes effect at the display's next wake.
- **Its posts.** Every live post, and a way to take each down.
- **Boards.** All of them, each as every screen that could show it draws
  it, and deleted from here. The admin page also makes and changes a board
  of any kind, its config as JSON (`Displays.define_board!`); the app only
  reads them. A config comes back without its picture bytes, and one saved
  without them keeps its pictures.
- **The device's settings.** The way it hangs, its inks, and the longest
  it sleeps (*Inks and sizes*).
- **Who can see it.** Its `audience`, told to whoever reads a release
  (SENTINEL.md, *Releases*), and the grants that can release onto it.

What is on a display is told to, and changed by, only a person at or above
its realm: a key below it learns the display is there and nothing else
(`open: false`). What is told is read at the display's own realm, so it is
what the device is given. A person is not held to the agents' 20 posts an
hour.

| | |
|---|---|
| `/admin/displays`, `/admin/displays/:id` | the displays; one display, with everything above |
| `/admin/displays/boards`, `/admin/displays/boards/:name` | the boards; one board, on each screen, and its form |
| `GET /v1/displays`, `GET /v1/displays/:id` | the displays, briefly; one with its `rotation`, `posts` and `boards` |
| `PATCH /v1/displays/:id { audience?, rotate?, palette?, max_sleep? }` | who can see it; how the device is set (*Inks and sizes*) |
| `GET /v1/displays/:id/frame` (`?board=<name>`) | the PNG of what it shows now, or of a board as it would draw it; an ETag saves sending it twice |
| `PUT /v1/displays/:id/rotation { rotation }` | the rotation, whole and in order |
| `POST /v1/displays/:id/next` | the next board |
| `POST /v1/displays/:id/show { board, ttl? }` | a board, up for `ttl` seconds |
| `DELETE /v1/displays/:id/posts/:post_id` | a post taken down |
| `GET /v1/display_boards`, `GET`, `PUT`, `DELETE /v1/display_boards/:name` | the boards; one read, made or changed, deleted |

Not built yet: adopting a pending device, rotating a token and revoking
from these pages (they are rake tasks, below); a board's editor in the
app; a person's own post of words or a picture (*Open questions*, 5).

Built, as rake tasks:

```sh
bin/rails hob:display:list
bin/rails "hob:display:adopt[ABC234,desk-trmnl,personal,jenner]"          # the code on its setup screen
bin/rails "hob:display:salver[desk-x4pro,xteink_x4pro,personal,jenner]" ROTATE=90   # prints the salver.json line
bin/rails "hob:display:board[calendar,view,personal,jenner]" CONFIG='{"view":"calendar"}'
bin/rails "hob:display:rotation[desk-trmnl]" ROTATION='[{"board":"calendar","seconds":300}]'
bin/rails "hob:display:frame[desk-trmnl]"                                  # draw what it shows now, into tmp/
bin/rails "hob:display:audience[desk-trmnl]" AUDIENCE='On the desk, in view on calls.'   # who sees it, for a release's reader
bin/rails "hob:display:reset[desk-trmnl]"                                  # a TRMNL: pending, a new code; salver: a new URL
bin/rails "hob:display:revoke[desk-trmnl]"
```

To be built:

**Upkeep** (not built) watches displays as it watches other things. A display not
seen for three times its `max_sleep`, or a TRMNL whose battery voltage
drops while it is supposed to be plugged in, becomes one notification
per outage.

## Schema

```
displays          ulid, name (unique), kind (trmnl | salver), model, roles text[] (screen, reader),
                  width, height, depth, rotate, realm, owner_id, token (unique), mac (trmnl; unique),
                  friendly_id (unique), status (pending | active | revoked), max_sleep,
                  rotation jsonb ([{ board, seconds, when }]), rotation_shift, battery_mv, rssi, firmware,
                  last_seen_at, last_sleep, log jsonb, config jsonb, timestamps
display_boards    ulid, name (unique), kind, owner_id, realm, config jsonb, stale_after, timestamps   [RLS]
display_posts     ulid, display_id, author_id, realm, role (screen | reader), title, content jsonb,
                  priority, until, cleared_at, sentinel_request_id, timestamps                         [RLS]
display_frames    ulid, display_id, source (board:<id> | post:<id> | clock | setup), source_digest,
                  digest, media_type, bytes, title, realm, rendered_at, served_at, timestamps
                  unique (display_id, source)                                                          [RLS]
```

A post to several displays is a row for each one.

## Build order

Steps 1, 2 and 5 are built, and so are most of 3, 4 and 6. What is left:
the hardware checks in 3, the `metrics` board and the rest of the views in
4, and salver's `streams` in 6.

1. **limner**: `/render` for HTML and URLs, the kit, Coolify on
   cadance, an `exposure.yaml` entry (tailnet only).
2. **Displays and frames, TRMNL first:** the BYOS endpoints, adoption,
   one `view` board (`calendar`), DisplaySweepJob. The desk TRMNL works
   from start to finish.
3. **The X4 Pro:** the salver routes and the no-op EPUB. Verify the S3
   timer wake and the repaint on the dock.
4. **Rotations,** then the other `view` boards, then `metrics` and
   `grafana`.
5. **Posts:** `display.show`, `display.clear`, `display.preview`,
   `display.list`.
6. **Readers:** today's post as an EPUB, the OPDS shelf, `display.send`.
   Then salver's `streams`, in salver.

## Open questions

1. **TRMNL details to check on the devices.** What the X and the
   four-colour OG are sent was read out of the firmware's source (1.8.24)
   and TRMNL's `/api/models`, not seen on a panel: the `Model` header's
   values, that 4-bit grey and four-colour indexed PNGs draw as meant, and
   how the red and yellow inks really look next to `#f00` and `#ff0`. Also
   still open: whether `filename` alone suppresses a redraw, and 2-bit
   grey on the OG (`og_plus` in TRMNL's own list), which hob does not send.
2. **Repaint flashing on the X4 Pro.** A full refresh every 5 minutes may
   be too much. salver could learn a partial refresh for a sleep screen
   that is only slightly different, but that is a firmware change, and
   salver's rule is to keep the diff thin.
3. **Grafana panels on 1-bit.** limner runs on cadance and reaches
   Grafana directly over the `coolify` network with a Viewer service
   account (`infra/coolify/limner/`), and a live panel renders. Dithered
   area fills are busy, though: `"mode": "threshold"` on the board, or a
   `metrics` board drawn for e-ink, may read better.
4. **2-bit for the Xteinks.** limner writes 2-bit BMPs (`depth: 2`), and
   CrossPoint's BMP reader accepts them according to its source. Nobody has
   yet looked at one as a sleep screen on a real panel.
5. **A person's own post from the phone.** "Put this on my desk" from the
   share sheet is a `display.show` the iOS app could call with the
   person's key. That is wanted, but it comes after agents.
6. **Who reads, back.** salver's planned KOSync return path (its NOTES.md,
   *Pillar 3*) would tell hob which posts a reader actually opened. An
   agent would find that worth knowing.
