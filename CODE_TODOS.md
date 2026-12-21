# code todos

*What the code says is left to do, on the same list as everything else.*

A TODO comment is a todo that only shows up when someone opens the file.
`CodeTodosSyncJob` reads the household's repos every six hours (`23
*/6 * * *` UTC, `config/recurring.yml`) and keeps one todo per item in a
single project, so they turn up in OmniFocus with the rest.

## What counts

- **A TODO comment.** `TODO` right after a comment opener (`# TODO fix`,
  `// TODO(jenner): x`, `/* TODO */`, a ` * TODO` docblock line), or
  `TODO:` later in a comment (`// Uncompressed size. TODO: Check`). A TODO
  in code or prose (`TODO = {`, "still TODO.") is not one. Markdown and
  other prose files are not read for these: docs that say "see TODO.md"
  are not work.
- **An unchecked box** (`- [ ] ...`) in a file named `TODO` or `TODOS`
  (`.md`, `.markdown`, `.txt`, or none), with its indented continuation
  lines. Checked boxes and plain bullets are not items, so a design doc
  called TODOS.md with no boxes gives nothing.

Skipped: `vendor`, `third_party`, `doc` (rdoc's and yard's output), `node_modules`, `dist`, `build`, and the
like; files over 512 KB; binaries; minified files, lockfiles, and maps.

## How it syncs

Each repo's default branch is read from GitHub as one tarball, at the
commit it points to. Each item gets a todo titled `<repo>: <text>`, with
notes holding the full text, where it is, a link to the line at that
commit, and a last line `hob-code-todo: <owner/repo> <key>`. The key
hashes the repo, path, text, and which occurrence of that text in the
file it is, so:

| the code | the todo |
|---|---|
| a new item | made in the project |
| the item moves within its file | kept |
| the item's text changes, or it moves to another file | the old one completed, a new one made |
| the item is gone | completed |
| the item is still there, and a person completed or dropped its todo | left alone: not made again |

Only repos read in full this run are reconciled: one GitHub would not
give us keeps its todos as they are. A run makes at most
`HOB_CODE_TODOS_MAX_CREATES` todos (50); the rest come next run. Todos
are found by their marker (`q: hob-code-todo:`, any status, in the
project), at most 500 of them.

## Setup

| env | |
|---|---|
| `HOB_CODE_TODOS_LIST` | the project: a list id (`jenner-omnifocus:abc123`, from `todo.lists`) or `<backend>:<project name>` (`jenner-omnifocus:Code TODOs`). It must exist; hob does not make projects |
| `HOB_CODE_TODOS_GITHUB_TOKEN` | **Contents: read** on the repos; falls back to `HOB_GITHUB_TOKEN`, which the red-branch watch keeps to checks and statuses |
| `HOB_CODE_TODOS_REPOS` | `owner/a,owner/b`; without it, every repo the token can read that a `HOB_UPKEEP_OWNERS` owner owns, not a fork and not archived |
| `HOB_CODE_TODOS_SKIP_REPOS` | `owner/a,owner/b` never read, whichever way the repos were chosen. Their todos are left as they are: drop them by hand |
| `HOB_CODE_TODOS_MAX_CREATES` | todos made per run, 50 |

The job does nothing, and says so in the log, until the list and a token
are set.

```sh
bin/rails hob:code_todos:sync DRY=1                     # what it would make and complete
bin/rails hob:code_todos:sync REPOS=jenrzzz/infra       # one repo, for real
```
