# metrics

*A hob that sweeps the hearth every night knows how much ash there was.
Ask it, and it will tell you whether the winter is getting colder.*

**Status.** Built 2026-12-25 as written here: the two tables, the
`Metrics` module, the five `metrics.*` capabilities (and MCP tools),
`hob:metrics:*`, and `/admin/metrics`. The companion app reports Apple
Health through `/v1/metrics` ("A person's app"); nothing else reports yet,
and no schedule is set up. The open questions at the end are open.

A household runs on numbers nobody is keeping. What the groceries cost
this month, how many kilowatt-hours the house drew, how long the baby
slept, how many evenings the kitchen was clean by nine. Each lives
somewhere (the budget, the utility's site, a sensor, someone's head), and
none of those places will say whether it is getting better. So:

- **A metric** is one thing the household counts: a unit, how the number
  is found, how a period's readings become one number, and which way the
  household wants that number to go.
- **A point** is one reading: a value, when it was true, and who reported
  it from where.
- **Agents report and read through the sentinel**; a person's own
  assistant gets the same capabilities as MCP tools
  ([CLAUDE_CODE.md](CLAUDE_CODE.md)). A person says what is counted.

**What does not go here.** A metric is a number over time and nothing
else. The order behind a grocery total is a [record](RECORDS.md), and the
transaction is the budget's ([BUDGET.md](BUDGET.md)): a point may say
where it came from in `source`, and hob does not follow it. A metric is
not a promise either. An [intention](INTENTIONS.md) has a stake, witnesses,
and terms that cannot be loosened on a Sunday night; a metric has a target
a person can move whenever they like. The two fit together: an intention's
`measure` can be "the week's number for the metric `kat-hours`", and its
witness then reads one number instead of adding up seven days.

## The contract

### Metric

```
{ id, name: "groceries", title: "Grocery spending",
  unit: "USD",
  measure: "Every transaction in the Groceries category, the day it posted",
  aggregate: "sum",          sum | mean | last | min | max
  period: "month",           day | week | month
  better: "lower",           lower | higher | near
  target: 900,               or null: only the trend matters
  tolerance: 1.5,            near only
  whose: "jenner", proposed_by: "muse", retired_at, realm,
  created_at, updated_at }
```

`measure` is how the number is found, in words, exactly enough that two
reporters would agree. It is the only thing that keeps a metric meaning
the same thing from one reporter to the next, so an agent reads it before
it reports.

**A metric is judged a period at a time.** `period` is the grain, and
`aggregate` is how that period's points become its number:

| aggregate | for | example |
|---|---|---|
| `sum` (the default) | amounts that add up | money spent, energy used, minutes of something |
| `mean` | levels | a weight, a temperature, hours slept a night |
| `last` | a running total | a balance, an odometer, the size of the backlog |
| `min`, `max` | the extreme | the coldest the nursery got |

Periods are days, weeks from Monday, and months **where the household is**
(`HOB_TIME_ZONE`), and are named by their first day. A point at 23:30 on
the 14th in Los Angeles belongs to the 14th, whatever UTC says.

**`better` is which way the number should go**, and `target`, when there
is one, is the line a period is held to:

| better | on target when a period's number is |
|---|---|
| `lower` | at or under `target` |
| `higher` | at or over `target` |
| `near` | within `tolerance` of `target`; needs a target |

At the line is on target, as with an intention. Without a target there is
still a trend.

### Point

```
{ at: "2026-12-14T08:00:00Z", value: 84.12,
  note: "Co-op", source: "budget.transactions",
  written_by: { principal: "muse", surface: "muse" } }
```

`at` is a time, or a date, which means that day's midnight where the
household is. It defaults to now and cannot be in the future. A value is
any number, negative ones included.

**A point is found by its instant.** There is one point per metric per
`at`:

- the same `at` with the same value writes nothing (`unchanged`), so an
  agent can report a whole history every week and a retried report is
  safe;
- the same `at` with another value **corrects** the point, and the point
  then says who corrected it. A correction keeps no history: a point is a
  reading, not evidence, and the evidence is wherever it was read from.

So a daily reading is named by its date and stays one point however often
it is reported. For a summed metric each amount is reported once, at the
time it happened: two purchases on one day are two points with two times,
or one point for the day's total, and the reporter picks one way and keeps
to it (this is what `measure` is for).

### Standing

`metrics.list` gives each metric with how it stands today:

```
latest  { at, value }                                   the newest point
this    { from, to, value, points, on_target, partial: true }   the period in progress
last    { from, to, value, points, on_target }          the last full period
before  { ... }                                         the one before it
trend   better | worse | flat                           last against before
```

**A period nobody reported in is absent, never zero.** hob cannot tell
nothing happening from nobody looking, and a zero it invented would read
as a perfect month of grocery spending. With either `last` or `before`
missing there is no `trend`. Near a target, closer is better.

`this` is partial and is not compared with anything: half a week of a
summed metric always beats a whole one.

### Operations

| operation | takes | gives |
|---|---|---|
| `Metrics.list` | optional `whose`, `retired` | `{ today, metrics: [metric + standing] }` |
| `Metrics.read` | `metric`; optional `by`, `from`, `to`, `limit` | `{ metric, by, from, to, series, summary, truncated }` |
| `Metrics.record` | `metric`, and `value` (with `at`, `note`, `source`) or `points: [{ value, at, note?, source? }]` (100 at most) | `{ metric, unit, points, changed, unchanged, this, last, trend }` |
| `Metrics.define` | `name`, and any of `title`, `unit`, `measure`, `aggregate`, `period`, `better`, `target`, `tolerance`, `retired`, `realm` | `{ metric, created, changed }` |
| `Metrics.delete` | `metric`; optional `from`, `to` | `{ metric, points, removed }` |

`read` folds one metric `by` day, week or month (the metric's own period
unless told), or gives every point as reported (`by: "points"`), oldest
first. Without `from` it goes back twelve periods. `from` and `to` are
dates or times; `to` a date includes that day. `summary` is the count,
min, max and mean of the series, its first and latest numbers, the change
between them, and whether that change is better, worse or flat. At most
1000 periods or points come back (200 unless told), the newest kept, and
`truncated` says when some were left out. `on_target` is given only when
the series is folded by the metric's own period: a monthly target says
nothing about a week.

A batch of `points` is all or nothing, and the error names the one that
would not do. An unknown argument is refused, never ignored, as everywhere
else.

### Defining, changing, retiring, removing

**A person says what is counted.** An agent proposes a metric with
`metrics.define`; the person deciding sees the name, the unit, the measure
and the realm, and the metric is theirs, not the agent's. Defining a name
that exists changes it, and says what changed.

Changing `aggregate`, `period`, `better` or `target` changes how every
past period reads from then on: the points are untouched, and the periods
are always folded from them when asked. That is the point of keeping
points and not totals, and it is why the change is a person's to confirm.

`name` and `realm` never change. The name is how every reporter finds the
metric. A realm is who may see every point; moving it down is
declassification, and a metric in the wrong realm is a new metric.

**Retiring is how a metric stops** (`retired: true`): it takes no more
points, leaves `metrics.list` unless asked for, and keeps everything it
has. It can be counted again.

**Delete removes for good**, and a person confirms it: the whole metric
and every point, or with `from` or `to` only the points in that stretch.
There is no retraction and nothing to restore, unlike records. One wrong
reading is not deleted: its `at` is reported again, corrected.

## Realms

A metric has a realm, and both tables are under row-level security: a
metric above the caller's clearance is not found, by any operation, so it
cannot be listed, read, or reported to. The household's electricity is
`household`. Someone's weight is `personal`, and an agent cleared for
`household` never learns it is being counted.

The usual caution holds: a number read out of a `personal` metric and
written into a `household` board post is a leak the IFC gate exists to
stop (DESIGN.md, "tool sinks"), and nothing checks it yet.

## Agents: the sentinel capabilities

| capability | kind | does |
|---|---|---|
| `metrics.list` | read | every metric in sight and how it stands |
| `metrics.read` | read | one metric over time, folded or point by point |
| `metrics.record` | act | report one reading, or up to 100 |
| `metrics.define` | act, **a person confirms** | start counting something, change how it is counted, or retire it |
| `metrics.delete` | act, **a person confirms** | remove a metric, or a stretch of its points, for good |

The last two ship marked `requires_person`: no rule allows them, for any
agent or under any glob. Reporting is allowed outright where a household
says so. A point harms nothing until someone acts on it, it says who
wrote it, and a wrong one is corrected by reporting it again.

Policy confines an agent to the metrics it is there to report, with a
constraint on `metric` as on any argument:

```sh
bin/rails hob:capabilities:sync                                   # boot does this too
for cap in list read; do
  bin/rails "hob:sentinel:policy[muse,metrics.$cap,allow]" LIMITS='{"per_hour":120}'
done
bin/rails "hob:sentinel:policy[muse,metrics.record,allow]" LIMITS='{"per_hour":30}' \
  CONSTRAINTS='{"metric":{"pattern":"^(groceries|dining-out)$"}}'
```

A person, from a terminal:

```sh
bin/rails "hob:metrics:define[groceries]" TITLE='Grocery spending' UNIT=USD BETTER=lower PERIOD=month TARGET=900 \
  MEASURE='Every transaction in the Groceries category, the day it posted'
bin/rails "hob:metrics:record[groceries,84.12]" AT=2026-12-24 NOTE='Co-op'
bin/rails hob:metrics:list
```

`/admin/metrics` shows every metric with this period, the last, the trend
and its last twelve periods drawn, and each metric's periods and latest
points with who reported them. It only reads.

## A person's app

```
GET  /v1/metrics?whose=&retired=true    metrics.list, with { principal, time_zone, realms }
POST /v1/metrics { name, … }            define or change one
POST /v1/metrics/points { metric, points: [{ value, at, note?, source? }] }
```

A person's key only. Defining needs no confirmation here, since the person
asking is the one who would confirm. The [companion app](clients/ios/README.md)
uses these to report Apple Health: one point a day, `personal` unless its
person says otherwise, in metrics named for them (`jenner-steps`). `points`
is filtered from hob's logs.

## A worked example: the grocery bill

1. Jenner's assistant defines `groceries` (the `hob:metrics:define` line
   above, or `metrics_define` from Claude Code): USD, summed by the month,
   lower is better, target 900.
2. A [schedule](SCHEDULES.md) wakes Muse every Monday. Muse reads the
   metric's `measure`, asks `budget.transactions` for last week's
   Groceries transactions, and reports them with `metrics.record`, each
   as `{ value, at: the day it posted, note: the payee }` with the
   transaction's time. Reporting a week it already reported changes
   nothing.
3. Anyone cleared for `household` asks `metrics.list` and reads that
   December stands at 612 so far, November came to 1,041 against a
   target of 900, and October was 870: `trend: worse`.
4. What to do about it is not hob's to say. An agent that is asked can
   read the months with `metrics.read` and the orders behind them in
   records, and say where the money went.

## Open questions

1. **Who reports, and when.** Nothing is scheduled here. A metric could
   name its reporter and its cadence and have hob queue the mission, the
   way `Intentions.watch!` does, and then say when a metric has gone
   stale. For now a schedule is made by hand and a quiet metric just has
   an absent period.
2. **Sensors.** [CLIMATE.md](CLIMATE.md) proposes readings pushed inward
   by a bridge, with zones, excursions and retention. A nursery
   temperature works here today as a `mean`, `near` metric reported by
   whatever can read the sensor, and that is less than CLIMATE.md asks
   for: no excursions, no bridge principal, no rollups kept apart from the
   points. Whether climate is built on these tables or beside them is not
   decided.
3. **Derived metrics.** A ratio (dollars per meal, kWh per degree-day) is
   two metrics and a division, and today the reader does the division.
4. **Telling someone.** A period that ends off target notifies nobody. An
   intention is the thing with consequences; whether a metric should say
   anything on its own, and to whom, waits for someone to want it.
5. **Retention.** Points are kept forever. A sensor reporting every
   minute would want rollups; nothing reports that often yet.
6. **On the screens.** A display board ([DISPLAY.md](DISPLAY.md)) or the
   companion app could show a metric's standing; neither does, but for the
   latest number beside each Apple Health metric the app reports.
