# The desk helper

Tells hob which app is in front on a person's own computer, and when no one is
there. What it sends, what it never does, and who is told:
[DAYBOOK.md](../../DAYBOOK.md), "Computers".

In the Hob app, **More → My day → Add a computer** gives a code. Then, on the
computer, signed in as yourself:

| | install, or update | remove |
|---|---|---|
| Mac (Terminal) | `curl -fsS https://<hob>/desk/install.sh \| sh` | the same, ending `\| sh -s remove` |
| Windows (PowerShell) | `irm https://<hob>/desk/install.ps1 \| iex` | `& "$env:LOCALAPPDATA\hob-desk\install.ps1" -Remove` |

Neither needs an administrator, nor any permission from macOS. `HOB_CODE` in
the environment is used instead of asking. Remove the computer in the app too.

| | Mac | Windows |
|---|---|---|
| the helper | `desk.js`, run by `osascript` | `Desk.cs`, compiled when `desk.ps1` starts |
| kept in | `~/Library/Application Support/hob-desk` | `%LOCALAPPDATA%\hob-desk` |
| started by | launchd, `place.amber.hob.desk` | the task `\Hob\Desk helper` |
| its log | `desk.log` there: starting, stopping, and trouble reaching hob. Never an app | the same |

- The two keep the same rules; change both.
- What hob could not be told is kept in memory, up to six days, and sent when
  it answers. A restart loses it.
- When hob answers 401, the computer was removed in the app: the helper stops
  and is not started again until the next sign-in.
- Windows counts input by device, and not a JetKVM's (`desk.ps1`, `-Ignore`).
- On Windows it must run in the session of whoever is at the screen, so
  starting `desk.ps1` over ssh sees nothing. Start the task.
