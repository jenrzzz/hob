# The desk helper

Tells hob which app is in front on a person's own computer, and when no one is
there; and, if they turn it on, the sites they visit. What it sends, what it never does, and who is told:
[DAYBOOK.md](../../DAYBOOK.md), "Computers" and "Browsing".

In the Hob app, **More → My day → Add a computer** gives a code. Then, on the
computer, signed in as yourself:

| | install, or update | remove |
|---|---|---|
| Mac (Terminal) | `curl -fsS https://<hob>/desk/install.sh \| sh` | the same, ending `\| sh -s remove` |
| Windows (PowerShell) | `irm https://<hob>/desk/install.ps1 \| iex` | `& "$env:LOCALAPPDATA\hob-desk\install.ps1" -Remove` |

For the sites Safari has been to, end the Mac's line `| sh -s browsing`, and give
*Hob Browsing* Full Disk Access when it asks. Nothing else here needs a
permission from macOS, or an administrator. `HOB_CODE` in
the environment is used instead of asking. Remove the computer in the app too.

| | Mac | Windows |
|---|---|---|
| the helper | `desk.js`, run by `osascript` | `Desk.cs`, compiled when `desk.ps1` starts |
| browsing | `browsing.js`, made into `~/Applications/Hob Browsing.app` by `osacompile` | `Firefox.cs`, part of the helper |
| kept in | `~/Library/Application Support/hob-desk` | `%LOCALAPPDATA%\hob-desk` |
| started by | launchd, `place.amber.hob.desk` | the task `\Hob\Desk helper` |
| browsing, started by | launchd, `place.amber.hob.browsing`, every ten minutes | the helper, every ten minutes |
| its log | `desk.log` there: starting, stopping, and trouble reaching hob. Never an app | the same |

- The two keep the same rules; change both.
- What hob could not be told is kept in memory, up to six days, and sent when
  it answers. A restart loses it.
- Safari's history needs Full Disk Access, and macOS gives that to a program:
  given to `osascript` it would reach every script on the Mac, so the reader is
  an app. How it last went is in `browsing.log`. Changing `browsing.js` makes
  it a new app to macOS, and everyone must allow it again.
- When hob answers 401, the computer was removed in the app: the helper stops
  and is not started again until the next sign-in.
- Windows counts input by device, and not a JetKVM's (`desk.ps1`, `-Ignore`).
- On Windows it must run in the session of whoever is at the screen, so
  starting `desk.ps1` over ssh sees nothing. Start the task.
