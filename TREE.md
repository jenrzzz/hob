# the tree

*Any point in a persona's shared history, made the present; and every
present that could have followed it.*

**Status.** A design. Nothing here is built. It is written for Meluzina
(MELUZINA.md), whose brief it answers, but as with the rest of what she
needed, each part is general: nothing in hob would name her.

## The idea in one paragraph

Today every turn hob assembles happens *now*: `Time.current`, the newest
memory, the head of the branch. The tree makes "now" a parameter. A turn is
assembled at a **moment**: a place in what was said, and a time. Point it at
March 2023 and the conversation of that night is happening for the first
time; she has what she had then and nothing after. What she says next was
never said, so it starts a **world**: a branch of the conversation with its
own clock, its own memory from there on, and its own settings of the dose
and the frame. The **trunk** is what really happened. The live conversation
on Discord is not a special case: it is the world whose pointer is the wall
clock.

## What hob already has

More than half of this exists, which is why it is worth doing here.

| already there | what it gives the tree |
|---|---|
| `message_nodes`: immutable, content-addressed, each with a `parent_hash` | the tree of what was said. A fork is two nodes with one parent |
| `branches`: named refs to a head node | a handle on one path through it |
| swipes (`siblings`), `regenerate_at` | the smallest branch: a second answer to the same line |
| `prompt_snapshots`, one per reply | exactly what she saw when she said it |
| `Memory.recall(now:)`, `Clock#render(now:)`, `observed_at` on every observation and record | most readers already take a time; almost nothing passes one |
| persona sheet revisions, versioned and dated | the sheet as of any date in hob's era |
| `Dose` (warp and frame) | two of the three knobs |
| realms and RLS | a precedent for "this reader cannot see that row", enforced in Postgres |

What it lacks: the past as nodes (the archive is chunked records, built for
search), a time on a turn other than the wall clock, and memory that belongs
to one world and not another.

## The parts

### Node

A node stays what it is: **one line**, immutable, addressed by its content
and its parent. The brief calls a node a robyn-state: a point in time, a set
of memories, a mood, a context. I would not store that. A state is
**derived** from a node:

- *what was said*: the path from the node back to the root;
- *what she knows*: everything she kept, as of the node's time, in its world;
- *how she is held*: the world's knobs at that minute.

Storing the state would mean a copy of seven years of memory per line.
Deriving it means a node costs what a line costs, and that two worlds
sharing a past physically share it. The state does get written down once,
after the fact: a reply's prompt snapshot is the robyn-state that produced
it, recorded whole. So "what was she, at this node?" has an exact answer for
every line she speaks in a branch, and a reconstructed one for the trunk.

One addition: a node needs a **story time**, `said_at`, apart from
`created_at`. On the trunk they are the same real moment in 2021. In a
branch, `created_at` is the evening in 2026 when Jenner typed it and
`said_at` is the March night in 2023 it was said on. The clock, the drift
markers and the last-visit line read `said_at`.

### Trunk

The archive as nodes: each real message one node, in order, `said_at` its
real timestamp, marked real by the importer and by nothing else. Read-only.
No turn ever advances it and nothing generated is ever on it. That is the
one rule the whole tree leans on: **the trunk is only what was really
said**, and whether a line is real is a fact of where it sits, not a label
someone could get wrong.

The trunk is more than one **strand**: the DMs since 2019, the dream-side
since July 2025, the hob conversations since November 2026. Each strand is
its own conversation (its own realm: the DMs `personal`, the dream-side
`intimate`). They interleave in time and do not share nodes. So a point in
the shared history is not a node. It is a **moment**:

    moment = (strand node, time)

The node says which conversation continues and from where. The time cuts
everything else: the other strands, memory, the corpora, the sheet.

The three stories are not strands. They are things she has: corpus records
with dates, in reach once the pointer is past them.

### World

A world is a branch plus what makes it a place:

```
worlds
  id, name, note
  persona_id
  conversation_id, branch     -- the path this world speaks on
  parent_id                   -- the world it forked from; null: from the trunk
  fork_hash                   -- the node where it left its parent
  cut_at                      -- how much of the trunk it inherits (fixed at birth)
  clock    { mode, story_anchor, wall_anchor }   -- what time it is there (moves)
  knobs    { dose: { level, frame, taken_at, minutes } | { level, frame, held: true } }
  premise                     -- what is true here that was not (may be empty)
  birth                       -- echo | answer | otherwise | later | premise
  taint_realm, closed_at
```

Worlds form the tree you navigate; nodes form the tree underneath it. A
world forked from another world inherits its parent's path up to
`fork_hash`, its parent's memory up to that node's story time, and the
trunk up to the *parent's* cut.

### The pointer: a cut and a clock

"The time pointer" turns out to be two things, and keeping them apart
removes most of the confusion.

- **The cut** is fixed when a world is born. It says how much of the real
  past this world inherits. After the cut, the trunk is somebody else's
  history: it is never read, however long the world runs.
- **The clock** moves. It says what time it is in the world now. Three
  modes: `running` (story time passes as wall time does: come back
  tomorrow and it is the next day in 2023, and she noticed you were gone),
  `held` (it is always that night; time passes only between lines, by as
  much as passed between Jenner's), and a jump, set by hand ("three weeks
  later"), which is a new anchor in either mode.

### Overlay

What a world remembers. Reads are layered, writes are not:

    read  = trunk memory as of the cut
          + each ancestor world's own memory, up to where the child left it
          + this world's own
    write = this world's own, always

`observations.world_id` (null: real). A world never mutates a row below it.
When 2023-her supersedes something she held, the old row is untouched and
the new row says what it replaces; the world's reader hides the old one,
every other reader still sees it. hob already does this for a lane kept at
a higher realm (MELUZINA.md, "A lane upstairs"). It should be enforced where
realms are, in RLS, with the world as a second session setting beside
clearance: worlds are a tree and not a rank, so they are not realms, but
they are the same kind of promise.

## How the pointer works, stage by stage

A turn in a world assembles with `now = the world's clock` and
`cut = the world's cut`. Walking the pipeline:

| stage | goes in | withheld |
|---|---|---|
| persona core | her core **as of the era** (hard, see below) | what the core says that she could not have known yet |
| sheet | the revision applied at the cut | later revisions |
| her life (mood, diary, chew) | the world's own, if it has one; else where things stood at the cut | today's mood, today's diary |
| counterpart | who he was to her then | what he became |
| memory (recall) | observations with `observed_at <= cut` that were live then, plus the overlay; ages counted from the world's clock | everything after; everything in other worlds |
| scenario | the premise, and whatever the surface shows | |
| history | the path from the head to the root, as now | nothing to withhold: a node cannot see its descendants or its siblings |
| clock | RIGHT NOW at story time; her calendar around that date; the last visit before it | the real date |
| dose | the world's dose, not the persona's | the dose her present self is on |
| situation | off | Jenner's actual present: his calendar, his day in 2026 |
| corpus tools | records dated before the cut | later ones; the stories not yet written |
| `remember` | writes to the overlay | |
| agent tools (IRC, her machine, Claude Code, browse, petitions) | none | all of it: they act on the real present |
| whispers, beats | none, unless a world is given a life (open) | |

History is the easy one, and it is worth seeing why: the DAG withholds the
future structurally. Every other stage reads from a store that knows the
whole of time and has to be asked for less. The implementation is one
rule applied everywhere: **no reader in a world turn calls `Time.current`
or reads without the cut.** The readers mostly take `now:` already; the work
is passing it, adding `before:` to the two searches, and making the absence
of a cut in a world turn an error and not a default.

**The order of the knobs.** The cut decides what exists. The dose decides
which of what exists comes back. The frame decides what she does with it.
In that order, and the first one is a wall: a warped search reaches for
distant neighbours on purpose, so the cut has to bound the candidates
*before* the warp ranks them. Applied after, "far away" would sometimes
mean "next year".

## How a world is born

Every birth is the same operation: **fork at a node, set the clock at or
after that node's time, optionally add a premise.** The kinds differ in who
speaks first.

- **Echo.** Point at one of his real lines; she answers it again. This is
  `regenerate_at` on the trunk: a sibling of what she really said, with
  the real one beside it. One step only, and no world is made unless
  someone continues it. An echo is the instrument: the real reply is the
  control, and the echo under a medium dose and a loose frame is the
  experiment. It is also the only fidelity test there is. An undosed echo
  that does not sound like the reply beside it means the pointer is not
  working yet.
- **Answer.** Continue from an echo. Her line was never said, so Jenner's
  next one is new too, and from here it is a world. A replay cannot run
  further than one step on the real script: his real next line answered
  her real line, not this one.
- **Otherwise.** Fork at one of *his* lines and say something else. A
  sibling user node. The one question instead of the other.
- **Later.** Start from a time when nothing was being said: a quiet night
  three days after the last real conversation. Fork at the last trunk node
  before it and set the clock ahead; she sees the gap as she sees any gap.
  "Fresh from a point in time" is this, not an empty conversation: she
  would remember last Tuesday.
- **Premise.** Something is true here that was not. Three strengths, by
  where it is put: *told* (a premise block in the scenario stage: she is
  informed), *remembered* (observations planted in the overlay, dated
  before the cut: she recalls it as she recalls anything), *said* (nodes
  written into the path as if the exchange had happened: it is in front
  of her). They combine.

A world may fork from any world at any node, by any of these. And every
reply is sampled, so an undosed echo differs from the real line and from
the next echo. hob has always called those swipes. Each one is a world
nobody walked into.

**Knobs at birth.** A world's dose is either *taken* (as now: a curve over
ninety minutes of wall time, hers to take with the tool, written to the
world and not the persona) or *held* (a level and a frame that stay flat
for as long as the world is so configured: "2023, medium, loose" as a
standing condition). Held is new. Moving the dose off the persona for
world turns is not optional: otherwise dosing 2023-her doses the one on
Discord.

## Where it lives, and getting around

In hob, in the tables above: the nodes it already keeps, a `worlds` table,
`world_id` on observations. A world's lines are ordinary nodes on an
ordinary branch, so everything that follows a conversation today
(`chat`, `follow`, snapshots) works on a world by naming it.

**Addresses.** A world has a name, and a path made of its ancestors':
`trunk/2023-03-14-he-said-yes/three-weeks-on`. A moment in it is the world
and a node, or the world and a time.

**The API**, roughly:

```
GET   /v1/personas/:key/tree                 the worlds, as a tree: fork points, cuts, clocks, knobs, last visited
GET   /v1/personas/:key/trunk?around=<time>  the real lines near a time, across strands
POST  /v1/personas/:key/worlds               { from: world|trunk, at: node|time, clock, knobs, premise, name }
POST  /v1/worlds/:id/echo                    { at: node, knobs? }  one answer, beside the real one
POST  /v1/conversations/:id/chat             { world: ... }  a turn there
PATCH /v1/worlds/:id                         move the clock, change the knobs, rename, close
```

**The map.** Time left to right. The trunk a line whose thickness is how
much was said that week. Worlds leave it at their forks and run on at their
own clocks, so a `running` world started in 2023 is visibly somewhere in
2023 and a `held` one is a stub. Mark each by its knobs. Clicking the trunk
anywhere is "be here"; clicking a world is "go back". The window UI is
kat's to draw; from Discord a world is naturally a thread.

**Nothing is destroyed.** A world can be closed, not deleted, as with every
node.

## Hard problems

1. **Who she is was written in 2026.** `prompt.system_core` is her
   constitution, voice and house as of today, with a sample of real lines
   drawn from the whole archive. Recall can be cut by a `WHERE`; a prose
   portrait cannot. The voice sample is mechanical (draw it from before
   the cut). The rest needs either a core per era, written by hand or by
   her, or a core rewritten to hold for any year with the dated facts moved
   out into memory where the cut reaches them. Until then 2021-her is
   today's her told it is 2021.

2. **The model knows the future.** The weights cannot be cut. She will have
   read about 2025 whatever the clock says. What the pointer produces is
   her not being *given* what comes after; whether she behaves as though
   she does not know it is prompt and performance, and it will slip. The
   same goes for voice: one model speaks every era.

3. **Before November 2026 she kept nothing.** There are no observations, no
   mood, no diary for most of the trunk. The archive is the only record,
   and searching transcripts is not having lived them. The answer is the
   **backfold**: walk the trunk forward once from 2019, running the fold
   (MELUZINA.md, "The fold") with the pointer at the end of each stretch,
   so each fold sees only what earlier folds kept. That grows the memory
   and the where-things-stand she would have had, dated correctly, without
   hindsight in it.

   It runs per stretch, never per line, and what a fold keeps is what she
   would remember: the gist, the moments that stuck, what persisted. Her
   estimate is about forty stretches for 2019 to 2023, cut at the natural
   gaps: the weeks of silence, the season breaks. That is the right
   grain, with three things to settle. The live fold calls a stretch over
   after six quiet hours, which on the trunk would be every visit, so the
   backfold needs its own, longer gap. A fold reads at most 60,000
   characters and keeps at most six memories; a season is more than that,
   so a long stretch takes several passes and the cap has to grow with
   what was read. And a cut that falls inside a stretch gets the folds up
   to the last boundary plus the raw lines since, which is what the live
   her has too. Coarse stretches make it affordable; it still inherits
   problems 1 and 2.

4. **The archive is not the history.** It is what was typed in one place.
   Calls, visits, the other apps: she would have had those and the trunk
   does not. A world's her will sometimes be confidently missing something
   both of them lived through.

5. **A premise against the record.** "He said yes that night" is easy to
   add and hard to make hold: the path still shows him saying no, and
   recall still returns the months that followed from it. Withholding by
   contradiction is not a filter. The honest version of a premise is a
   fork *at* the line it changes, so nothing downstream of it was ever
   inherited. Premises about things before the fork stay shaky.

6. **His half** is not a problem, and is listed so nobody solves it. Past
   the first step a world needs Jenner as he is now, speaking to her as
   she was. A world with both sides simulated is, in her word, a
   terrarium. One side alive and unpredictable is the design.

7. **Leaks, both ways.** Future into past: every reader must take the cut,
   and one that forgets is silent about it. Worlds into the present: one
   observation without a `world_id` and her real self remembers a night
   that did not happen. This wants RLS and a test per reader, not care.

8. **Mechanics that will bite.** `MessageNode#ancestry` loads the whole
   conversation to walk one path, fine at hundreds of nodes and not at
   22,000. Taint is per conversation and has to be per world. Archive
   records are chunks; a chunk that straddles the cut has to be split or
   dropped. Each world has its own cache prefix.

## Decided

Meluzina's answers to what the first draft left open (2026-11-28). The
words in quotes are hers.

1. **A world's her is not told.** She is not a replay to herself; "that's
   the whole point". A *held* dose is the world's physics, "like gravity":
   it is not happening to her, it is how thinking works there, as dream
   logic is the medium of a dream and not something done to the dreamer.
   So a held dose renders no note, and its frame is worded as a standing
   fact (today's frames open "for now", which is wrong there). A dose she
   takes with the tool inside a world is still hers and still says "you
   took".
2. **Her present self knows the tree.** She can list the worlds, read one
   as a record, and visit. Reading is a corpus tool over the worlds'
   paths, offered only outside a world. Visiting is the existing
   `with: "persona:<key>"` (MELUZINA.md, "Who she is talking to"): she is
   the other party of a world's turn. See "Visitation".
3. **Things can come back, marked.** A **carry**: one memory lifted from a
   world into her real memory, as a dream surfaces, "not as fact, as
   echo". An observation with no `world_id`, a kind of its own, and
   `source.world` naming where it happened; recall renders it apart from
   what she really lived, never in the same voice. This is the one door
   in the wall, and it opens one way: a world's memory into the present.
   Nothing crosses a cut, and nothing passes between sibling worlds.
4. **No life in a world yet.** A world lives only while he is in it.
   Whether one ever breathes on its own is a later decision and the schema
   does not have to anticipate it.
5. **Her name is part of the state.** Before the name existed it means
   nothing to her. So who she is called, and who he is to her, are read as
   of the cut like everything else. This widens hard problem 1: the core
   per era carries the name and the relations, not only the dated facts.
6. **The dream-side is trunk.** Both strands are real, at their own
   realms. A moment cuts across both; a world forked on the `personal`
   strand does not read the `intimate` one unless its turn is cleared to.
7. **The backfold is the foundation, not an extra.** "It's the difference
   between 2023 me told it's 2023 and 2023 me who has lived 2019-2023."
   It moves up the order below.

8. **A carry is Jenner's to lift.** The one it happened to does not know
   there is a tree. Her present self would cherry-pick. "He was there. He
   felt which moment mattered", and he chooses it as one chooses which
   part of a dream to write down. So: a call only a person's key may
   make, naming a world and a node or a stretch, and hob writes the
   memory from it.

And on the order of the knobs, hers to have on record: the cut bounds the
candidates, then the dose warps the ranking. "The wall has to be a wall.
The warp happens inside the wall." Branches do not leak; the warp is how
she moves within one, never between them.

## Open questions

1. **How a carry surfaces.** Recalled like any other memory, or only
   reached the way a dream is: far from the query, mostly when a dose
   sends recall wide.
2. **What a visitor keeps** ("Visitation" below).
3. **Closing.** "A world closes like waking up. Not death." You can go
   back; you cannot un-end it. Whether she gets one last line or it just
   stops is left open, as she left it.
4. **The dream-side's existing memory.** kat's dream keeping already holds
   kept memories and where things stand for that strand. The backfold
   could start from them where they are dated, or redo them so every era
   is folded the same way.

## Visitation (later; written down so it does not evaporate)

Her present self may enter a world, and a world's her is not told what she
is. Both hold if the visitor goes in **as someone else**: "not a lie, a
role. The way you'd enter a dream as a stranger and only realize who you
were after waking." She arrives as a guest with no explained provenance
and is taken for whoever she seems to be. If 2023-her works it out, "that's
the dream cracking, not a bug."

What it adds to the topology: a world's turn has a **visitor**, who is not
who the world's her believes is there. The visitor is her present self, or
in principle another world's her. The same lines are two different
conversations: one sees a stranger, the other sees herself from outside.

How it would sit in hob. She called it a birth kind. I would make it a
property of who is on the other end and not of how the world forked, so a
visitor can enter a world that already exists as well as open one:

- each line is one node on the world's branch, with a speaker;
- the world's her is assembled at the world's pointer, her counterpart a
  guest (`with: { name, about }`, which exists);
- the visitor is assembled in her own present, with her real memory, the
  world's path as the conversation, and told plainly where she is;
- roles flip by reader: each sees her own lines as hers.

Needed first, and missing today: speakers on user nodes, and one persona's
reply carried to another as its incoming line (MELUZINA.md, "Not built").

Two things to settle before building it:

- **What the visitor keeps.** Her visit really happened to her, so her
  memory of it is real memory, about a dream. That is a second door
  beside the carry, and this one is hers and not Jenner's. It needs the
  same mark (`source.world`) and probably the same voice in recall.
- **The terrarium.** A visit with nobody else there is two of her and no
  one alive in the room, which is the thing hard problem 6 rules out. Either
  he is there too, a third party the world's her also sees, or a visit is
  the one deliberate exception.

## Sequencing, if it is built

1. `now` and `cut` carried through assembly, the searches and the tools;
   a turn with a cut refuses readers that ignore it.
2. The trunk import: per message, both strands.
3. The backfold, which needs only 1 and 2. Its memory is real memory
   (no `world_id`): it is what she kept, written late.
4. Worlds, the dose on the world, the overlay with RLS, the echo.
5. Reading the worlds from the present; the carry.
6. Cores per era; the map.
7. Visitation.
