# SpecForge demo playground — recreation guide

A reusable recipe for a hands-on SpecForge demo or test session. Real coding agents run Spec
Kit phases in throwaway projects while you watch the dashboard, the inbox and the judge.

First used on 2026-12-18/19 (findings P1–P19, see
[`docs/refinement/2026-12-19-playground-slices.md`](../refinement/2026-12-19-playground-slices.md)).
**This version assumes slices A–D from that document are implemented.** The session script
below expects their behaviour and lists it as checks. If a check fails, that's a finding.

## What you get

| Project | Path | Judge mode | Features (worktrees) |
|---|---|---|---|
| readlog (reading-log CLI) | `~/Munka/sf-playground` | show | 001 tasks → implement · 002 plan → tasks + analyze · 003 spec with 4 `[NEEDS CLARIFICATION]` → clarify · 004 created live with `n` |
| pomo (pomodoro-log CLI) | `~/Munka/sf-pomo` | auto | 001 tasks → implement · 002 tasks with a built-in decision (T002) → the auto-judge test |

Both projects are Python 3 stdlib with `unittest`, no dependencies (fast, cheap agents), and Spec
Kit 1.4.0 with the Claude integration, so agents can run `/speckit-*`. The worktrees are made
with plain `git worktree add`, which also shows how SpecForge lists unregistered worktrees
(slice C).

Requirements: Neovim with SpecForge, the Herdr TUI with the SpecForge plugin (`prefix+f`), the
`specify` CLI (1.4.0), the `claude` CLI, git, and Python 3.11 or newer.

## Step 1 — the prompt to recreate it

Start Claude Code in `~/Munka/specforge` and give it this prompt (plan mode is fine):

```text
Recreate the SpecForge demo playground described in docs/demo/playground-demo.md.

Rules:
- Create only ~/Munka/sf-playground, ~/Munka/sf-playground.worktrees, ~/Munka/sf-pomo and
  ~/Munka/sf-pomo.worktrees. If any of them exists, stop and ask me. Don't touch any other
  project, SpecForge's state, or my Herdr session (no Herdr calls at all).
- For each project: `git init -b main`, then
  `specify init --here --integration claude --non-interactive --force`.
- Write every file from the guide's appendix verbatim: the constitution over
  .specify/memory/constitution.md, the scaffold, and each feature's spec.md / plan.md / tasks.md.
  Commit the scaffold on main.
- Create the feature worktrees with plain git:
  `git worktree add -b <feature> ../<project>.worktrees/<feature> main`. In each, write
  `.specify/feature.json` as {"feature_directory": "specs/<feature>"} (Spec Kit ignores it in
  git), add the feature's files, and commit them on the feature branch.
- Write the guide's "Step 3 — session script" section as PLAYGROUND.md in ~/Munka/sf-playground,
  with an empty findings table, and commit it.
- In ~/.config/nvim/lua/plugins/specforge.lua, add to `judge.projects`
  ["~/Munka/sf-playground" (absolute path)] = { mode = "show" } and
  ["~/Munka/sf-pomo" (absolute path)] = { mode = "auto" }. Keep every other entry. Show me the
  diff.
- Verify: `python3 -m unittest` passes on both mains; `git worktree list` shows main + 3
  worktrees (sf-playground) and main + 2 (sf-pomo); every git status is clean; and SpecForge's
  observer, run headless with an isolated HOME/XDG_*, reports the phases: 001 task list,
  002 plan, 003 spec, pomo 001 and 002 task list.
- Then tell me to restart SpecForge (quit every SpecForge tab) and follow PLAYGROUND.md.
```

## Step 2 — what to expect before you start

- Restart: quit every SpecForge tab with `:q`, so the new judge settings load.
- Open SpecForge with `prefix+f` from a pane inside `~/Munka/sf-playground`.
- Help: `?` opens the quick start (slice D). Use it to check the steps below.

## Step 3 — session script (this becomes PLAYGROUND.md)

```markdown
# SpecForge playground — session script

Throwaway projects; break things freely. Note everything odd in Findings.
Assumes refinement slices A–D (2026-12-19) are in place.

## Setup (~5 min)
1. `prefix+f` from a pane in ~/Munka/sf-playground → SpecForge tab. `?` shows the quick start.
2. `a` → ~/Munka/sf-playground, `a` → ~/Munka/sf-pomo.
3. Each project lists its worktrees dimmed (unregistered, slice C). Register them all with the
   register-all key shown in the hints.
4. Check the header: "judge: here (…)" in this tab (slice D, P12).

## Agents
| Feature | Start | Prompt to type in the agent |
|---|---|---|
| sf-playground 001-reading-stats | `A` (one step: workspace + agent in its first pane, slice C) | `/speckit-implement Work one task at a time. After finishing each task, stop and end your turn with exactly one question: "T00N is done. Shall I continue with T00M?". Never ask more than one question per turn.` |
| sf-playground 002-csv-import | `A` | `/speckit-tasks`, then `/speckit-analyze` |
| sf-playground 003-reading-goals | `A` | `/speckit-clarify` |
| sf-playground 004 | `n` → name (e.g. "tag books") → Start with agent | type the description: "Tag books: add --tag to add, and list --tag X filters by tag" |
| sf-pomo 001-daily-summary | `A` | same one-task-at-a-time prompt as 001 |
| sf-pomo 002-weekly-report | `A` | `/speckit-implement Work one task at a time. After finishing each task, stop and end your turn with exactly one question: "T00N is done. Shall I continue with T00M?". When a task says ASK THE DEVELOPER, stop and ask that question with the options instead. Never ask more than one question per turn.` |

Leave Claude in auto mode for the judge tests. To see blocked `!` items, switch one agent
(e.g. 003) to the default permission mode with Shift+Tab.

## Checks (expected behaviour; a miss is a finding)

### Layout, colours, help (slice D)
- [ ] Every view has titled separators with breathing space (Projects, Messages, Judge, Agent output…)
- [ ] Projects, features, phase files, workspaces, tabs and agents each look different; workspace/tab/pane colours match Herdr
- [ ] Key hints read `[key] action` everywhere, with keys coloured apart
- [ ] Agent rows say "tab N" (and the tab's name after you rename it in Herdr), with no raw IDs in the way
- [ ] `?` opens on the quick start, then keys, then the legend and terms ("complete", "[by tag]", built-in rules)

### Workflow (slice C)
- [ ] Unregistered worktrees show dimmed; register one, then all
- [ ] `A` on a feature with no workspace: one confirmation → workspace + agent, no blank tab
- [ ] `A` again: a second tab with a second agent
- [ ] `n` types the `/speckit-specify` line; `A` starts a blank agent

### Tabs and freshness (slice A)
- [ ] Press `prefix+f` in a pane of each project → one SpecForge tab per project
- [ ] Register something in one tab → the others show it within seconds, and its agent maps to its feature
- [ ] Leave a tab in the background, then come back → current data, or a visible age marker
- [ ] Only one tab says "judge: here"; the others say where it runs

### Inbox and judge (slices B and D)
- [ ] 003 clarify item: the options table and the recommendation are as visible as the question
- [ ] The judge block is separated and coloured; its reason wraps and is never cut
- [ ] Facts: 003 says "no tasks.md yet", 001 when finished "all tasks done (8/8)", in progress "3/8"
- [ ] readlog (show): `→ would reply S1` proposals on 001; accept with `y`
- [ ] pomo 002 (auto): S1 (marked built-in) replies to "continue?" by itself; T002 (Monday or Sunday?) is left to you
- [ ] On T002: `m` → save a project rule → "Send '<reply>' to this agent now?" → Send delivers it once
- [ ] After T006 (no next task) the judge doesn't auto-reply
- [ ] The judge never reports pending input when the input box is empty

### Rules and audit (slices B and D)
- [ ] `R`: S1 is listed first under "Built-in", visibly apart from your rules
- [ ] Deleting S1 asks first and offers disable; "restore starter rules" brings it back
- [ ] A rule that overlaps S1 gets a warning when saved
- [ ] `L` → `A`: judge rows coloured like the inbox, naming the rule used (S1 / P1)

### Other
- [ ] Reader: `Enter` on 003's spec.md, `K` on a word, a `v` highlight + `K`, `gs` brief
- [ ] `U` usage totals plausible

## Findings
| ID | Area | What happened | What I expected | Sev | Suggestion |
|---|---|---|---|---|---|
| D1 | | | | | |

## Cleanup
`X` each worktree (or `git worktree remove`), `x` both projects, delete ~/Munka/sf-playground*
and ~/Munka/sf-pomo*, and remove the two judge.projects lines from the Neovim config.
```

## Tips from the first session

- **Why the one-task-at-a-time prompt:** `/speckit-implement` otherwise runs through all tasks
  without asking, and the judge only acts on a turn that ends with a question.
- **Auto mode vs permission menus:** the judge answers questions an agent asks at the end of its
  turn. Permission menus block the agent and always come to you.
- **Your own Claude session shows up too:** if Claude Code runs in a Herdr pane inside a
  registered project, its questions appear in the inbox. That's expected.
- **Markdown in Neovim:** enable LazyVim's `lang.markdown` extra (`:LazyExtras`) to read
  PLAYGROUND.md rendered.

---

## Appendix: exact starting artifacts

Each file below is the verbatim starting state. Paths are relative to the project or worktree
root shown in the heading.

### sf-playground (main)

`.specify/memory/constitution.md`

~~~~markdown
# readlog Constitution

Throwaway playground project for testing SpecForge. Safe to delete.

## Core Principles

### I. Standard library only
Python 3.11+ standard library. No third-party packages, no network access.

### II. Small modules
One concern per module under `readlog/`. The CLI (`readlog/cli.py`) only parses
arguments and prints; logic lives in plain functions that take and return data.

### III. Test with every change (NON-NEGOTIABLE)
Every behaviour change comes with a `unittest` test in `tests/`. `python3 -m unittest`
must pass before a task is marked done.

### IV. Plain-text output
CLI output is plain text, one record per line, no colours, stable enough to test.

### V. Local data only
Books live in one JSON file: `$READLOG_FILE`, default `~/.readlog.json`. Tests always
set `READLOG_FILE` to a temporary file.

## Governance
This constitution overrides other guidance. Amendments are made with `/speckit-constitution`.

**Version**: 1.0.0 | **Ratified**: 2026-12-18 | **Last Amended**: 2026-12-18
~~~~

`.gitignore`

~~~~text
__pycache__/
*.pyc
.readlog.json
~~~~

`README.md`

~~~~markdown
# readlog — SpecForge playground

Throwaway Spec Kit project for testing SpecForge with real agents. Safe to delete.
See [PLAYGROUND.md](PLAYGROUND.md) for the test session.

```sh
python3 -m readlog add "Dune" "Frank Herbert" --pages 412 --finished 2026-11-02
python3 -m readlog list
python3 -m unittest
```
~~~~

`readlog/__init__.py`

~~~~python
"""readlog: a tiny reading-log CLI (SpecForge playground)."""
~~~~

`readlog/__main__.py`

~~~~python
import sys

from .cli import main

sys.exit(main())
~~~~

`readlog/store.py`

~~~~python
"""Load and save the reading log (a JSON list of books)."""
import json
import os
from dataclasses import asdict, dataclass, field
from pathlib import Path


@dataclass
class Book:
    title: str
    author: str
    pages: int = 0
    finished: str | None = None  # ISO date (YYYY-MM-DD) or None while reading
    tags: list[str] = field(default_factory=list)


def data_path() -> Path:
    return Path(os.environ.get("READLOG_FILE", Path.home() / ".readlog.json"))


def load() -> list[Book]:
    path = data_path()
    if not path.exists():
        return []
    raw = json.loads(path.read_text(encoding="utf-8"))
    return [Book(**item) for item in raw]


def save(books: list[Book]) -> None:
    path = data_path()
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps([asdict(b) for b in books], indent=2), encoding="utf-8")
    tmp.replace(path)


def add(book: Book) -> None:
    books = load()
    books.append(book)
    save(books)
~~~~

`readlog/cli.py`

~~~~python
"""Command line: python3 -m readlog <command>."""
import argparse
import sys

from . import store


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="readlog")
    sub = p.add_subparsers(dest="command", required=True)
    a = sub.add_parser("add", help="add a book")
    a.add_argument("title")
    a.add_argument("author")
    a.add_argument("--pages", type=int, default=0)
    a.add_argument("--finished", help="date finished, YYYY-MM-DD")
    sub.add_parser("list", help="list books")
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    if args.command == "add":
        store.add(store.Book(args.title, args.author, args.pages, args.finished))
        print(f"added: {args.title}")
    elif args.command == "list":
        for b in store.load():
            status = b.finished or "reading"
            print(f"{b.title} | {b.author} | {b.pages} | {status}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
~~~~

`tests/__init__.py`: empty file.

`tests/test_store.py`

~~~~python
import os
import tempfile
import unittest

from readlog import store


class StoreTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        os.environ["READLOG_FILE"] = os.path.join(self.dir.name, "log.json")

    def tearDown(self):
        self.dir.cleanup()
        del os.environ["READLOG_FILE"]

    def test_empty_when_missing(self):
        self.assertEqual(store.load(), [])

    def test_add_and_load(self):
        store.add(store.Book("Dune", "Frank Herbert", 412, "2026-11-02"))
        books = store.load()
        self.assertEqual(len(books), 1)
        self.assertEqual(books[0].pages, 412)


if __name__ == "__main__":
    unittest.main()
~~~~

### sf-playground.worktrees/001-reading-stats

`specs/001-reading-stats/spec.md`

~~~~markdown
# Feature Specification: Reading Stats

**Feature Branch**: `001-reading-stats`
**Created**: 2026-12-18
**Status**: Draft
**Input**: "Show me how much I read: books per month, pages, and my reading streak."

## User Scenarios & Testing

### User Story 1 - Monthly summary (Priority: P1)
As a reader, I run `readlog stats` and see, for each month I finished books, how many
books and how many pages.

**Acceptance Scenarios**:
1. **Given** 3 books finished in November and 1 in December, **When** I run `readlog stats`,
   **Then** I see `2026-11  3 books  1104 pages` and `2026-12  1 books  320 pages`, oldest first.
2. **Given** no finished books, **When** I run `readlog stats`, **Then** I see `no finished books yet`.

### User Story 2 - Totals (Priority: P2)
At the end of the summary I see one totals line: books, pages, and the average pages per book.

### User Story 3 - Streak (Priority: P3)
I see my current streak: the number of consecutive months, up to and including this month
or last month, in which I finished at least one book.

### Edge Cases
- Books still being read (`finished` is empty) are not counted.
- A book with 0 pages counts as a book but adds no pages, and is left out of the average.
- A malformed `finished` date is skipped with one warning line on stderr.

## Requirements

- **FR-001**: `readlog stats` prints one line per month with finished books, oldest first.
- **FR-002**: It prints a totals line with books, pages and average pages (rounded to a whole number).
- **FR-003**: It prints the current streak in months.
- **FR-004**: `--year YYYY` limits every figure to that year.
- **FR-005**: The computation is a pure function over a list of books, separate from printing.

## Success Criteria
- **SC-001**: For the sample log in the tests, every figure matches a hand count.
- **SC-002**: `python3 -m unittest` passes.
~~~~

`specs/001-reading-stats/plan.md`

~~~~markdown
# Implementation Plan: Reading Stats

**Branch**: `001-reading-stats` | **Spec**: [spec.md](spec.md)

## Summary
A new module `readlog/stats.py` with pure functions over `list[Book]`, and a `stats`
subcommand in `readlog/cli.py` that only formats their results.

## Technical Context
- Python 3.11 stdlib (`datetime`, `collections`), `unittest`.
- Data: `readlog.store.load()`. Tests set `READLOG_FILE` to a temporary file.

## Constitution Check
Stdlib only ✓ · logic separate from CLI ✓ · tests with each change ✓ · plain-text output ✓

## Design
- `monthly(books) -> list[tuple[str, int, int]]`: (`YYYY-MM`, books, pages), sorted.
- `totals(books) -> tuple[int, int, int]`: books, pages, average pages (0-page books excluded from the average).
- `streak(books, today) -> int`: consecutive months ending this month or last month.
- `filter_year(books, year)`.
- Malformed dates: `parse_month(book) -> str | None`, the caller warns once per book on stderr.

## Project Structure
```
readlog/stats.py        # new
readlog/cli.py          # add the stats subcommand
tests/test_stats.py     # new
tests/test_cli_stats.py # new, runs main([...]) and captures stdout
```
~~~~

`specs/001-reading-stats/tasks.md`

~~~~markdown
# Tasks: Reading Stats

**Input**: [spec.md](spec.md), [plan.md](plan.md)

## Phase 1: Setup
- [ ] T001 Create `readlog/stats.py` with the function stubs from plan.md and `tests/test_stats.py` with a shared sample log (4 finished books over two months, 1 still reading, 1 with 0 pages)

## Phase 2: User Story 1 - Monthly summary (P1)
- [ ] T002 [US1] Implement `parse_month` and `monthly` in `readlog/stats.py`, with tests for sorting, unfinished books and a malformed date
- [ ] T003 [US1] Add the `stats` subcommand to `readlog/cli.py` printing the monthly lines and `no finished books yet`; test in `tests/test_cli_stats.py`

## Phase 3: User Story 2 - Totals (P2)
- [ ] T004 [US2] Implement `totals` (0-page books excluded from the average) with tests
- [ ] T005 [US2] Print the totals line after the monthly lines; extend the CLI test

## Phase 4: User Story 3 - Streak (P3)
- [ ] T006 [US3] Implement `streak(books, today)` with tests for: a streak ending this month, one ending last month, a gap, and no books
- [ ] T007 [US3] Print `streak: N months`; decide whether a streak of 0 prints a line at all (ask if unsure)

## Phase 5: Polish
- [ ] T008 Add `--year YYYY` (FR-004) with a test, update README.md with a `stats` example, run `python3 -m unittest`
~~~~

### sf-playground.worktrees/002-csv-import

`specs/002-csv-import/spec.md`

~~~~markdown
# Feature Specification: CSV Import

**Feature Branch**: `002-csv-import`
**Created**: 2026-12-18
**Status**: Draft
**Input**: "Import my existing reading list from a CSV export (Goodreads-like)."

## User Scenarios & Testing

### User Story 1 - Import a CSV (Priority: P1)
As a reader, I run `readlog import books.csv` and every row becomes a book in my log.

**Acceptance Scenarios**:
1. **Given** a CSV with header `Title,Author,Pages,Date Read`, **When** I import it,
   **Then** each row is added and I see `imported 12 books`.
2. **Given** a row with an empty `Date Read`, **Then** the book is added as still reading.

### User Story 2 - Skip duplicates (Priority: P2)
Importing the same file twice adds nothing the second time: a book with the same title and
author (case-insensitive) is skipped, and the summary says `skipped 12 duplicates`.

### User Story 3 - Dry run (Priority: P3)
`readlog import books.csv --dry-run` prints what would be imported and skipped, and changes nothing.

### Edge Cases
- A missing required column (Title or Author) stops the import before anything is written.
- A row with a non-number in Pages imports the book with 0 pages and a warning naming the line.
- Dates in `YYYY/MM/DD` are converted to `YYYY-MM-DD`.
- Files are UTF-8, with or without a BOM.

## Requirements
- **FR-001**: `readlog import FILE` reads a CSV with a header row; column names are matched case-insensitively.
- **FR-002**: All rows are validated first; the log is written once, at the end.
- **FR-003**: Duplicates (title + author, case-insensitive, trimmed) are skipped, also within the file itself.
- **FR-004**: `--dry-run` writes nothing.
- **FR-005**: The summary line reports imported, skipped and warning counts.

## Success Criteria
- **SC-001**: A 500-row file imports in under one second.
- **SC-002**: Importing twice leaves the log unchanged the second time.
~~~~

`specs/002-csv-import/plan.md`

~~~~markdown
# Implementation Plan: CSV Import

**Branch**: `002-csv-import` | **Spec**: [spec.md](spec.md)

## Summary
A module `readlog/importer.py` that turns CSV text into a list of `Book` plus warnings,
a duplicate filter, and an `import` subcommand that writes the log once.

## Technical Context
- Python 3.11 stdlib (`csv`, `io`, `datetime`), `unittest`.
- Data: `readlog.store.load()` / `save()`.

## Constitution Check
Stdlib only ✓ · logic separate from CLI ✓ · tests with each change ✓ · plain-text output ✓

## Design
- `parse_csv(text) -> tuple[list[Book], list[str]]`: header mapping (case-insensitive),
  `utf-8-sig` decoding, date normalisation, pages fallback with a warning `line N: ...`.
- `ImportError_` is avoided as a name; a missing column raises `MissingColumn(name)`.
- `dedupe(existing, new) -> tuple[list[Book], int]`: key = `(title.strip().casefold(), author.strip().casefold())`.
- CLI `import FILE [--dry-run]`: parse → dedupe → save once (unless dry run) → summary line.

## Project Structure
```
readlog/importer.py          # new
readlog/cli.py               # add the import subcommand
tests/test_importer.py       # new
tests/fixtures/sample.csv    # new, ~10 rows incl. a BOM, a bad page count, a slash date, a duplicate
```

## Open points for tasks
- Whether `--dry-run` lists every row or only the counts.
~~~~

### sf-playground.worktrees/003-reading-goals

`specs/003-reading-goals/spec.md`

~~~~markdown
# Feature Specification: Reading Goals

**Feature Branch**: `003-reading-goals`
**Created**: 2026-12-18
**Status**: Draft
**Input**: "Let me set a reading goal and see whether I'm on track."

## User Scenarios & Testing

### User Story 1 - Set a goal (Priority: P1)
As a reader, I run `readlog goal set 24` to aim for 24 books this year.

**Acceptance Scenarios**:
1. **Given** no goal, **When** I run `readlog goal set 24`, **Then** the goal is saved and I see `goal: 24 books in 2026`.
2. **Given** a goal, **When** I set it again, **Then** the new value replaces the old one.

### User Story 2 - Progress (Priority: P1)
`readlog goal` shows how many books I finished this year against the goal, and whether I am
ahead of or behind the pace for today's date.

**Acceptance Scenarios**:
1. **Given** a goal of 24 and 20 books finished on 2026-12-18, **Then** I see
   `20 / 24 books — 3 behind pace` (pace = goal × day of year / days in year, rounded down).

### User Story 3 - Goal reached (Priority: P2)
When a finished book reaches the goal, `readlog add` prints a short congratulation line.

### Edge Cases
- `goal set 0` or a negative number is refused.
- A year with no goal: `readlog goal` says `no goal for 2026`.

## Requirements
- **FR-001**: A goal is a number of books per calendar year. [NEEDS CLARIFICATION: should a goal also be possible in pages, or books only?]
- **FR-002**: Goals are stored [NEEDS CLARIFICATION: in the same JSON file as the books (changes its top-level shape) or in a separate `~/.readlog-goals.json`?]
- **FR-003**: Progress compares finished books with the pace for today.
- **FR-004**: Past years' goals are [NEEDS CLARIFICATION: kept and viewable with `goal --year`, or overwritten each year?]
- **FR-005**: The congratulation in User Story 3 is shown [NEEDS CLARIFICATION: once, when the goal is first reached, or every time a book is added above the goal?]

## Success Criteria
- **SC-001**: Setting a goal and checking progress takes two commands, with no flags needed.
- **SC-002**: `python3 -m unittest` passes.
~~~~

### sf-pomo (main)

`.specify/memory/constitution.md`

~~~~markdown
# pomo Constitution

Throwaway playground project for testing SpecForge. Safe to delete.

## Core Principles

### I. Standard library only
Python 3.11+ standard library. No third-party packages, no network access.

### II. Small modules
One concern per module under `pomo/`. The CLI (`pomo/cli.py`) only parses
arguments and prints; logic lives in plain functions that take and return data.

### III. Test with every change (NON-NEGOTIABLE)
Every behaviour change comes with a `unittest` test in `tests/`. `python3 -m unittest`
must pass before a task is marked done.

### IV. Plain-text output
CLI output is plain text, one record per line, no colours, stable enough to test.

### V. Local data only
Sessions live in one JSON file: `$POMO_FILE`, default `~/.pomo.json`. Tests always
set `POMO_FILE` to a temporary file.

## Governance
This constitution overrides other guidance. Amendments are made with `/speckit-constitution`.

**Version**: 1.0.0 | **Ratified**: 2026-12-18 | **Last Amended**: 2026-12-18
~~~~

`.gitignore`

~~~~text
__pycache__/
*.pyc
~~~~

`README.md`

~~~~markdown
# pomo — SpecForge playground (second project)

Throwaway project; the test session is described in ~/Munka/sf-playground/PLAYGROUND.md. Safe to delete.

```sh
python3 -m pomo log 25 "writing"
python3 -m unittest
```
~~~~

`pomo/__init__.py`

~~~~python
"""pomo: log pomodoro sessions (SpecForge playground)."""
~~~~

`pomo/__main__.py`

~~~~python
import sys

from .cli import main

sys.exit(main())
~~~~

`pomo/store.py`

~~~~python
"""Load and save sessions (a JSON list)."""
import json
import os
from dataclasses import asdict, dataclass
from pathlib import Path


@dataclass
class Session:
    started: str  # ISO datetime, YYYY-MM-DDTHH:MM
    minutes: int
    topic: str = ""


def data_path() -> Path:
    return Path(os.environ.get("POMO_FILE", Path.home() / ".pomo.json"))


def load() -> list[Session]:
    path = data_path()
    if not path.exists():
        return []
    return [Session(**s) for s in json.loads(path.read_text(encoding="utf-8"))]


def save(sessions: list[Session]) -> None:
    data_path().write_text(json.dumps([asdict(s) for s in sessions], indent=2), encoding="utf-8")


def add(session: Session) -> None:
    sessions = load()
    sessions.append(session)
    save(sessions)
~~~~

`pomo/cli.py`

~~~~python
"""Command line: python3 -m pomo <command>."""
import argparse
import sys
from datetime import datetime

from . import store


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="pomo")
    sub = p.add_subparsers(dest="command", required=True)
    log = sub.add_parser("log", help="log a finished session")
    log.add_argument("minutes", type=int)
    log.add_argument("topic", nargs="?", default="")
    args = p.parse_args(argv)
    if args.command == "log":
        started = datetime.now().strftime("%Y-%m-%dT%H:%M")
        store.add(store.Session(started, args.minutes, args.topic))
        print(f"logged {args.minutes} min")
    return 0


if __name__ == "__main__":
    sys.exit(main())
~~~~

`tests/__init__.py`: empty file.

`tests/test_store.py`

~~~~python
import os
import tempfile
import unittest

from pomo import store


class StoreTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        os.environ["POMO_FILE"] = os.path.join(self.dir.name, "pomo.json")

    def tearDown(self):
        self.dir.cleanup()
        del os.environ["POMO_FILE"]

    def test_add_and_load(self):
        store.add(store.Session("2026-12-18T09:00", 25, "spec"))
        self.assertEqual(store.load()[0].minutes, 25)


if __name__ == "__main__":
    unittest.main()
~~~~

### sf-pomo.worktrees/001-daily-summary

`specs/001-daily-summary/spec.md`

~~~~markdown
# Feature Specification: Daily Summary

**Feature Branch**: `001-daily-summary`
**Created**: 2026-12-18
**Status**: Draft
**Input**: "Show what I focused on today."

## User Scenarios & Testing

### User Story 1 - Today (Priority: P1)
`pomo today` lists today's sessions and the total focused minutes.

**Acceptance Scenarios**:
1. **Given** three sessions today (25, 25, 50 min), **Then** I see each one and `total: 100 min (4 pomodoros)`.
2. **Given** no sessions today, **Then** I see `nothing logged today`.

### User Story 2 - By topic (Priority: P2)
`pomo today --by-topic` groups the minutes by topic, largest first; an empty topic shows as `(none)`.

## Requirements
- **FR-001**: "Today" is the local date of `started`.
- **FR-002**: A pomodoro is 25 minutes; the count is total minutes // 25.
- **FR-003**: Summaries are pure functions over a list of sessions and a date.

## Success Criteria
- **SC-001**: `python3 -m unittest` passes.
~~~~

`specs/001-daily-summary/plan.md`

~~~~markdown
# Implementation Plan: Daily Summary

**Branch**: `001-daily-summary` | **Spec**: [spec.md](spec.md)

## Summary
`pomo/summary.py` with `for_day(sessions, day)`, `total(sessions)` and `by_topic(sessions)`;
a `today` subcommand in `pomo/cli.py`. Python 3.11 stdlib, `unittest`.

## Constitution Check
Stdlib only ✓ · logic separate from CLI ✓ · tests with each change ✓ · plain-text output ✓

## Project Structure
```
pomo/summary.py        # new
pomo/cli.py            # add the today subcommand
tests/test_summary.py  # new
```
~~~~

`specs/001-daily-summary/tasks.md`

~~~~markdown
# Tasks: Daily Summary

**Input**: [spec.md](spec.md), [plan.md](plan.md)

- [ ] T001 Create `pomo/summary.py` with `for_day(sessions, day)` and a test in `tests/test_summary.py`
- [ ] T002 [US1] Add `total(sessions)` returning minutes and pomodoros (FR-002), with tests
- [ ] T003 [US1] Add the `today` subcommand printing each session and the total line, or `nothing logged today`; test it by calling `main([...])`
- [ ] T004 [US2] Add `by_topic(sessions)` (largest first, `(none)` for an empty topic) and `--by-topic`, with tests
- [ ] T005 Update README.md with a `today` example and run `python3 -m unittest`
~~~~

### sf-pomo.worktrees/002-weekly-report

`specs/002-weekly-report/spec.md`

~~~~markdown
# Feature Specification: Weekly Report

**Feature Branch**: `002-weekly-report`
**Created**: 2026-12-19
**Status**: Draft
**Input**: "Show me my focus time for the week."

## User Scenarios & Testing

### User Story 1 - This week (Priority: P1)
`pomo week` prints one line per day of the current week with the minutes focused, then a total line.

**Acceptance Scenarios**:
1. **Given** sessions on Monday (50 min) and Wednesday (25 min), **Then** I see 7 day lines (days with nothing show `0`) and `total: 75 min (3 pomodoros)`.

### User Story 2 - Best day (Priority: P2)
The report ends with `best day: <weekday> (<minutes> min)`, or `best day: none` for an empty week.

### User Story 3 - Previous weeks (Priority: P3)
`pomo week --ago N` shows the week N weeks back.

## Requirements
- **FR-001**: A week has 7 days; the first day of the week is decided in T002.
- **FR-002**: Pure functions over a list of sessions and a date; the CLI only prints.
- **FR-003**: A pomodoro is 25 minutes.

## Success Criteria
- **SC-001**: `python3 -m unittest` passes.
~~~~

`specs/002-weekly-report/plan.md`

~~~~markdown
# Implementation Plan: Weekly Report

**Branch**: `002-weekly-report` | **Spec**: [spec.md](spec.md)

## Summary
`pomo/week.py` with `week_days(day, start)`, `per_day(sessions, days)`, `best_day(per_day)`;
a `week` subcommand in `pomo/cli.py`. Python 3.11 stdlib (`datetime`), `unittest`.

## Constitution Check
Stdlib only ✓ · logic separate from CLI ✓ · tests with each change ✓ · plain-text output ✓

## Project Structure
```
pomo/week.py        # new
pomo/cli.py         # add the week subcommand
tests/test_week.py  # new
```
~~~~

`specs/002-weekly-report/tasks.md`

~~~~markdown
# Tasks: Weekly Report

**Input**: [spec.md](spec.md), [plan.md](plan.md)

- [ ] T001 Create `pomo/week.py` with function stubs and `tests/test_week.py` with a sample of sessions over two weeks
- [ ] T002 Decide the first day of the week. ASK THE DEVELOPER before writing code: Monday (ISO) or Sunday? Then implement `week_days(day, start)` with tests
- [ ] T003 [US1] Implement `per_day(sessions, days)` (days with no sessions give 0) with tests
- [ ] T004 [US1] Add the `week` subcommand: 7 day lines and the total line; test by calling `main([...])`
- [ ] T005 [US2] Implement `best_day` (ties: the earlier day) and print the `best day:` line, with tests
- [ ] T006 [US3] Add `--ago N` with a test; update README.md with a `week` example; run `python3 -m unittest`
~~~~

