# Hob companion (iOS)

A notification surface for the household. When the sentinel needs a person —
an agent petitions for a capability, or a request's policy says `confirm` —
hob pushes to this app; the item opens, you read what was asked and what the
steward or reviewer thought, comment, and grant, build, allow, or deny.
It is a phone-sized `hob:sentinel:pending`, plus one way in: **Share to
Hob** (below), which turns photos into a mission for an agent.

The server side is `Push` (`app/services/push.rb`) behind `Notify.person`,
and `POST /v1/devices` for the phone to register. See
[SENTINEL.md](../../SENTINEL.md), "Petitions and the forge".

## Signing in

**Sign in** opens hob's `/app/sign_in` in the system sign-in sheet. You sign
in there as for hob's admin page (your passkey, at the household's
provider) and confirm. hob redirects to `hob://signed-in` with a one-time
code, and the app trades it with its PKCE verifier at `POST /v1/app_sessions`
for a key of its own, surface `app:<device name>`, kept in the keychain.
Signing in again from the same device replaces that key. Revoke it on the
admin page's Keys. **Use a key instead** still takes a pasted key.

## Share to Hob

The `HobShare` extension puts **Hob** in the share sheet for up to five
images (or a bit of text, or a link). It asks who the mission is for (the
agents recent missions went to are offered; any name can be typed) and what
they should do, and queues it with `POST /v1/missions`: the first line of
what you wrote is the title, the rest the brief, the photos its
`attachments`. Each photo is downsampled to 2048px and re-encoded as a JPEG
under hob's 5 MB blob limit, which also leaves its location and other
metadata behind. With no realm given, hob queues the mission at the lower
of your key's clearance and the agent's.

The agent sees the images on the mission it leases, fetches them at
`GET /v1/missions/:id/attachments/:digest`, and mails one on by digest with
`hob.mail.send_files` (MUSE.md), which you still confirm in the inbox
here, with the photo in front of you.

The extension has no sign-in of its own: it uses the app's key, kept in a
shared keychain group (`keychain-access-groups` in both targets'
entitlements). The app re-saves its key and server URL there at every
launch, so sign in, or just open the app once after updating, before
sharing. That group needs a signed build, so on an unsigned simulator
build the extension says to sign in first.

## Build

Requires Xcode 27 or later and [xcodegen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). The `.xcodeproj` is generated from `project.yml` and ignored.

A push to `main` that touches `clients/ios/` also builds the app on GitHub and
sends it to TestFlight (`.github/workflows/ios.yml`); see
[TESTFLIGHT.md](TESTFLIGHT.md) for how, and the setup it needs.

```bash
cd clients/ios
bin/build            # xcodegen generate + simulator build
bin/build run        # …then boot a simulator, install, launch
SIM="iPhone 17" bin/build run
open Hob.xcodeproj   # or work in Xcode after `xcodegen generate`
```

To land in the inbox straight away on a simulator, hand the app a key the way
the Ruby clients take one (a key saved in the app still wins):

```bash
SIMCTL_CHILD_HOB_URL=http://devbox:3400 SIMCTL_CHILD_HOB_KEY=hob_… bin/build run
```

Without `xcode-select` pointing at Xcode, set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (the script does).

### From another machine

`bin/sim` runs the app on a simulator on a Mac while you (or an agent) edit
it somewhere without Xcode. It copies `clients/ios` to `~/build/hob-ios` on
the Mac over ssh, builds there, launches on a simulator of its own ("Hob
Dev"), and brings the screenshot back:

```bash
echo user@mac > ../../tmp/ios-sim/mac   # or HOB_SIM_MAC; mkdir -p the folder first
bin/sim up                # everything, from nothing
bin/sim run               # after an edit: build, install, launch, screenshot
bin/sim ui                # what is on screen
bin/sim tap "Deny"
bin/sim look dark accessibility-large
bin/sim                   # the rest of the commands
```

The app talks to a hob on the editing machine through an ssh tunnel, on
loopback at both ends. That hob has its own database
(`hob_ios_development`) and no provider or push keys, and holds the invented
petitions and requests in `dev/sample.rb`: one in every status. Decide them
freely; `bin/sim seed` puts them back. Files it keeps are in `tmp/ios-sim`.

The Mac needs Xcode, xcodegen, and, for `ui`, `tap`, `type`, and `scroll`,
[AXe](https://github.com/cameroncooke/AXe) 2.3 or later unpacked in
`~/build/hob-ios/tools/axe`. The build is signed to nobody (ad hoc), which is
enough for Health; push and the share extension's key need a phone.

### On your phone

Push needs a real device signed by a paid developer account. Open
`Hob.xcodeproj`, set your team under Signing & Capabilities (the Push
Notifications capability is already in the entitlements), pick the phone, Run.
A development build registers a **sandbox** token; a TestFlight build a
**production** one. The app tells hob which, so either works.

### Smoke test

`HobUITests` runs against a real hob with something pending: it opens the
petition and the request the inbox shows, comments, and denies each. With a
dev server reachable from the Mac (an `ssh -R 3400:127.0.0.1:3400` from the
hob box makes it `localhost:3400`):

```bash
HOB_URL=http://localhost:3400 HOB_KEY=hob_… SHOT_DIR=$PWD/shots xcodegen generate
xcodebuild test -project Hob.xcodeproj -scheme Hob \
  -destination "platform=iOS Simulator,id=<udid>" -derivedDataPath build CODE_SIGNING_ALLOWED=NO
```

`SignInUITests` walks the sign-in sheet against a development hob (no
`HOB_OIDC_ISSUER`, so its sign-in is a developer form): add
`HOB_SIGN_IN_AS=jenner` to the `xcodegen generate` line, clear the
simulator's saved key with `xcrun simctl keychain <udid> reset`, and pass
`-only-testing:HobUITests/SignInUITests`.

The variables go into the scheme (the generated project is gitignored, so
the key stays out of git). Screenshots land in `SHOT_DIR`; the tests skip
when nothing is pending.

## Wiring it to hob

1. **A key for you.** On the hob box:
   ```sh
   bin/rails "hob:key[jenner,phone]"        # a person's key, shown once
   ```
   Agent and surface keys are refused: only a person decides petitions.
2. **APNs on hob.** The same token-auth key kat uses works for every app on
   the team. Set on hob's Coolify app (runtime, not build-time):

   | var | value |
   |---|---|
   | `APNS_KEY` | the `.p8` contents (newlines may be `\n`-escaped), or `APNS_KEY_PATH` |
   | `APNS_KEY_ID` | the key id from the developer portal |
   | `APNS_TEAM_ID` | the team id |
   | `APNS_BUNDLE_ID` | `place.amber.hob` (the default) |

3. **In the app.** Settings: server URL, paste the key, Connect. It asks for
   notification permission and registers the phone (`POST /v1/devices`).
   *Send a test notification* goes through hob and Apple end to end and says
   what went wrong if it did not.

Every launch re-registers the token; a token Apple reports dead is deleted.
Several people can each register their phones; every person's phone hears
about every petition and request, because any person may decide.

## What arrives

| when | title |
|---|---|
| the steward refers a petition (or the charter says `confirm`) | `hob: <agent> petitions for a capability` |
| a request's rule says `confirm`, or the reviewer escalates | `hob: <agent> asks for <capability>` |
| the forge starts a build | `hob: forging <capability> for <agent>` |
| a pull request is ready | `hob: PR ready for <capability>` |
| a build fails | `hob: build failed for <capability>` |
| a ward check's run changed something | `ward: <headline>` |
| a threat the ward watches moves, or it proposes something | `ward: exposed: <title>`, `ward: proposes: …` |

The payload carries `hob: { kind: petition|request|ward-run|ward-threat, id, status }`; tapping
opens that item. The ntfy message hob posts to `HOB_NOTIFY_URL` carries the
same item as its click action, `hob://petition/<id>`, so the ntfy app's
notification opens this app too. Banners for the same item collapse, so the latest state
replaces the last.

## The tabs

**Inbox** is what waits on you, then what was settled lately. **Overview** is
the admin home page: the ward, model usage, missions, schedules, agents, open
loops, your situation and the board (`GET /v1/dashboard`, `Dashboard`).
**Ward** is the findings, and **More** the rest: grants, displays, history, people,
records, keys, usage, the forge, shortcuts, settings. A
notification opens its item in the tab it belongs to.

## Deciding

A request's screen shows what allowing it would do, laid out by hob
(`Sentinel::DecisionContext.card`): the photo a mail would send, a segment to
play, the record a delete would take, both people a merge would join. Under
it are the grant it was asked under, what deciding cost, and the agent's
other asks. When an agent quotes you and hob spot-checks it, **I never said
that** denies the request and freezes the agent.

A petition's grant can be given its own guidance and constraints, or none of
the proposed ones. **Grants** lists what every agent holds; each can be
edited, and shows every change made to it. **History** is
everything ever asked, filtered by hob and loaded as you scroll.

**Releases** (SENTINEL.md): a grant's screen has a Release section where its
rule covers something that lands somewhere: how far down the agent may send
things, where a board lands, who reads them (the reviewer or you), and what
it may send. A request that would go down a realm says so above its
arguments, held or done; one that went out has **Recall**, which takes down
what it put up and has you read that grant's releases from then on.
History filters to releases.

**Displays**, under More, lists the screens and readers with what each is
showing, as a picture. A display's own screen has that picture larger,
**Next board**, and its rotation: tap a slot to change how long it is up
and in which window of the week, swipe to remove it or show it now, Edit to
reorder. Below are the boards it could show (open one to see it as that
screen draws it, add it to the rotation, or show it for a while), the posts
on it (swipe to take one down), the grants that can release onto it, and
who can see it, which you can edit: the release reviewer is told. What
changes goes up at the display's next wake. **Boards** lists every board;
making and editing one is on hob's admin page (DISPLAY.md, *People: admin
and API*).

## Apple Health

**More → Health** reports numbers from Apple Health to hob as your own
[metrics](../../METRICS.md): steps, active energy, exercise, sleep, weight,
resting heart rate and heart rate variability, each only if you turn it on.
Turning one on asks for that one in Health's own sheet, and, the first time,
which way is better, a target, and the realm (`personal` unless you say
otherwise; it can't change later). The metric is named for you
(`jenner-steps`) and made with `POST /v1/metrics`; one that exists is used as
it stands, so its target, unit and aggregate can be changed on hob.

- **One number a day**, never the samples behind it, named by its date in the
  household's time zone, wherever the phone is. A day with nothing in Health
  is not reported.
- The first report covers 90 days. Each later one sends the last 14 again,
  which corrects a day a watch filled in late and changes nothing else.
- Where hob averages the days, steps, energy and exercise wait for the day to
  end; where it sums them, today counts as it goes.
- A night's sleep belongs to the day it ends (18:00 to 18:00), and time two
  devices both saw counts once.
- If you share only recent history, the day it begins partway through is
  skipped.
- A day whose data is later deleted from Health keeps its point on hob:
  remove it with `metrics.delete`.

HealthKit wakes the app when there is something new (`HKObserverQuery` with
background delivery), which needs Background App Refresh, and Health cannot be
read while the phone is locked, so a report can be hours late. Opening the app
always reports. Forgetting the key, or signing in as someone else, turns it
all off. Health never tells an app that reading was refused: it looks like no
data.

## Shortcuts and Siri

Four actions run without opening the app, from Siri, Spotlight, the Shortcuts
app, the Action Button, or a personal automation (a time, an alarm, CarPlay,
an NFC tag). **More → Hob shortcuts** opens them in Shortcuts. Each uses the
app's key, so it does what you may do; signed out, it says to sign in.

| action | does | gives back |
|---|---|---|
| **Capture a Todo** ("Capture in Hob") | `POST /v1/todos`: a title, and a note or a flag if set, into the inbox of your primary backend ([TODOS.md](../../TODOS.md)) | the todo's id |
| **Ask an Agent** | `POST /v1/missions`, as the share sheet does without photos: the first line is the title | the mission's id |
| **Record a Number** | one point, timed now, on a metric you pick ([METRICS.md](../../METRICS.md)), with `source: "shortcut"` | the number |
| **What's Waiting** ("What's waiting in Hob") | counts what the inbox is waiting on you for and names the newest three | how many |

- Record a Number offers every metric your key sees that is not retired. Each
  run is its own point, so a summed metric adds them up; one that Health
  reports by the day is better left to Health.
- Ask an Agent offers the household's agents that are not frozen, the last
  one asked first.
- hob's own words come back when it refuses: no todo backend, a mission above
  an agent's clearance, a retired metric.

## Open loops

Tapping an open loop, under **People** or on someone's page, opens it. Reword
it or correct its kind and **Save**; hide it until a day, or wake it; **Close**
it, saying how it was settled; or **Dismiss** it as never having been one,
and, for a message, stop that sender's address from opening any more. A
snoozed loop leaves the People list but stays on the person's page.
[PEOPLE.md](../../PEOPLE.md), "Loop", has what each does.

## Location

**More → Location** records where the phone goes, precisely, and shows what
hob has a day at a time. It is off until you turn it on, and only you can read
the trail: [LOCATIONS.md](../../LOCATIONS.md).

- Allow it **Always**, with **Precise Location** on, or it records only while
  Hob is open, or next to nothing. The screen says when either is missing.
- **Moving**, GPS runs and a place is kept every 10 metres, farther apart at
  speed (every three seconds or so), and never closer than the error in it.
  Anything worse than 100 metres is dropped.
- **Still** for four minutes, GPS stops, and iOS watches a 100 metre circle
  around the phone, or, where it can't (a simulator), waits for a move of 500 or
  so. It wakes Hob when the phone leaves, even if iOS had closed it, so the first hundred metres or two of a trip can be missing. Closing Hob
  yourself from the app switcher can stop this until you open it again.
- Places go to hob every couple of minutes and wait on the phone while it
  cannot be reached.
- Turning it off stops the recording; hob keeps what it has until you delete
  it, a day or everything, with your passkey. Forgetting the key turns it off
  and drops what had not been sent.

`xcrun simctl location <udid> start --speed=12 <lat,lon> <lat,lon> …` drives
the simulator along a route.

## My day

**More → My day** has two switches, both off until you turn them on, and your
log a day at a time: [DAYBOOK.md](../../DAYBOOK.md). Both need **Location**
recording, and **Always**.

- **Tell agents where I am now**: home or away for the household; places you
  name, and whether you are driving or walking, for agents cleared for
  `personal`. Mark one place as home first.
- **Keep a log of my days**: for you, and agents granted `daybook.read`. iOS
  asks about motion, workouts and sleep; what you refuse is left out.
- **Music and games**: link Last.fm and Steam, and hob asks them itself. Each
  needs the household's key first (`LASTFM_API_KEY`, `STEAM_API_KEY`).
- **Computers**: **Add a computer** shows a line to run on it and a one-time
  code. Name apps never to record there, or tap one in a line of the log.
- **Browsing**: keeps the sites Firefox and Safari have been to, for that person
  alone. Safari needs a second line run on one Mac. Name sites never to keep, or
  tap one in a line of the log.
- Tap a line to name its place, mark it private, correct it, or take it out.
- **Settings → Focus → a Focus → Add Filter → Hob** says you are busy while
  that Focus is on.

A simulator has no motion sensor, so trips there go by speed.

## Contacts

**More → People → Import contacts** (the button at the top) lists everyone in
the phone's contacts with a number or an email address. Pick some or all,
choose the realm for anyone new (`personal` unless you say otherwise), and
import. Names, nicknames, numbers, email addresses, birthdays and
anniversaries are sent, for those you picked and no one else; notes, photos
and street addresses are never read. Each row then says what hob did, and
where a number is already under another name it asks whether they are the same
person. [PEOPLE.md](../../PEOPLE.md) has the rules.

It happens only when you do it: a contact changed later is not sent until you
import it again, which adds what is new. If you share only some contacts with
Hob, **Share more contacts** adds to them (iOS 18 and later).

## A fresh passkey

The app's key does not expire, so on its own it cannot do what could not be
undone or would outlast it. hob answers those with `403` and `status:
"elevation_required"`: purging records, adding or deleting a principal, minting and
rotating keys, unfreezing an agent, and editing gofer and herald keys.
Revoking a key only takes away and may be urgent, so it asks nothing. The app then opens
`/app/sign_in?purpose=elevate` in a browser sheet that keeps no cookies, hob
asks the provider for a login now (`prompt=login`) and checks the ID token's
`auth_time` is within two minutes, and the one-time code that comes back
raises that key, and no other, for ten (`POST /v1/elevation`,
`Session.withPasskey`).

## The ward

A `ward:` notification opens the run it is about: the triage, its next
steps, and the findings that changed. **All Findings** (or the Ward
tab) lists everything open; **Select** acknowledges several at once, with a
note and a date to be asked again. Acknowledging changes nothing on a
server. **Check Now** queues an audit (`POST /v1/ward/checks/:slug/run`).
A threat's screen shows what the ward proposes, to confirm or decline. See
[WARD.md](../../WARD.md) and [THREATS.md](../../THREATS.md).

## Layout

```
Hob/
  HobApp.swift          @main; wires AppDelegate and the Session
  AppDelegate.swift     APNs token callbacks
  PushCenter.swift      permission, registration, foreground banners, tap → route
  PushEnvironment.swift sandbox or production, from the provisioning profile
  Session.swift         connection, inbox, navigation, device registration
  HobClient.swift       hob's API with a person's key
  Models.swift          Petition, SentinelRequest, JSONValue, decisions
  Config.swift          server URL in defaults, key in the keychain
  DashboardModels.swift the Overview's numbers
  HouseModels.swift     people and records
  ContactReader.swift   the phone's contacts, as cards for hob
  KeyModels.swift       principals, and hob's, gofer's and herald's keys
  UsageModels.swift     model usage and the forge
  SentinelModels.swift  what a request would do, grants, history
  WardModels.swift      findings, runs, checks, threats
  MetricModels.swift    metrics, as reported to and read from hob
  TodoModels.swift      a todo, as captured
  Shortcuts/            the actions Siri and Shortcuts run, and what they pick from
  DaybookModels.swift   a person's day, and what is reported for it
  Daybook/              motion, workouts and sleep for the daybook, and the Focus filter
  LocationModels.swift  a person's trail, as reported and read
  Location/             recording where the phone goes, and what waits to be sent
  Health/               Apple Health: the kinds, reading a day at a time, reporting
  Views/                Inbox, Overview, Ward and More (the tabs), and what they open
HobShare/               the share extension (compiles Config, HobClient, Models too)
  ShareViewController   the extension's entry: hosts ShareView
  ShareModel.swift      what was shared, who it is for, sending the mission
  SharedImage.swift     downsample + JPEG, from the file, without metadata
  ShareView.swift       the one screen
```
