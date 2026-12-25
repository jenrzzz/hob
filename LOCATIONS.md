# locations

*Where a person has been, as precisely as their own phone knows it, for that
person alone.*

The companion app ([clients/ios](clients/ios/README.md), "Location") records
it once a person turns that on, and hob keeps it in `location_fixes`.

## Whose it is

A trail says where someone sleeps, who they see, and when the house is empty.
So it is held more tightly than anything else hob keeps:

- **Only its person reads it.** RLS filters by realm, and two people in the
  house can be cleared for the same realm, so `Locations`, the only door,
  also reaches only the caller's own. No argument names anyone else.
- **No agent reads it.** There is no `locations.*` capability, and an agent's
  key is refused.
- **One thing is made from it, and only if they turn it on:** the daybook
  ([DAYBOOK.md](DAYBOOK.md)), which has names and times and no coordinates.
  From it [situation](SITUATION.md) can be told home, away or a place the
  person named. The trail itself is in no prompt.
- Fixes are stored in the realm of the phone's key, as high as it goes.
  Request logs filter `fixes`.

Whoever runs the database, or has a backup of it, can read it: it is not
encrypted beyond what the disk is.

## A fix

```
{ at, latitude, longitude, accuracy,      metres: the true place is probably this near
  still?,                                 settled here: silent until it leaves
  altitude?, speed?, course?,             metres, metres a second, degrees from true north
  surface }                               the key's: which phone
```

A fix is itself by person, instant and phone, so a phone that heard no answer
sends it again and nothing doubles.

| | |
|---|---|
| `GET /v1/locations?from=&to=` | `{ person, fixes, truncated, kept: { count, first, last } }`, oldest first, 10,000 at most |
| `POST /v1/locations` | `{ person, fixes }`, 500 at most → `{ recorded, refused: [{ index, reason }] }`. `person` must be whose key it is |
| `DELETE /v1/locations?from=&to=` | for good, everything if no times are given. Needs a fresh passkey |

Nothing expires. A trail is kept until its person deletes a day of it, or all.

A gap is not a place: the phone was off, had no signal it trusted, was still,
or was not recording. Still leaves a fix as it begins and the next as it ends.
