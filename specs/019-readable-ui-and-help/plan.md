# Implementation Plan: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · **Date** 2026-12-21 · [Specification](spec.md)

## Summary

Findings P1, P3, P4, P6, P7, P8, P9, P10, P12, P17 and P19 from the 2026-12-19 playground, the look of the lines that 016–018 added, and D1 from 016's dogfooding. Most of this slice changes the look; one part changes behaviour (D1).

The design ([UX design](design.md) has the wireframes and the reasoning):

- **One voice per line, one loud thing per screen.** SpecForge speaks in ink, the agent in italic, and the judge behind a teal rule `│`. The agent's question message is the only shaded band, with a `▌` bar (inline virtual text) in the signal colour (design, Principles).
- **Separators (FR-001–FR-003):** `ui.separator(title, width)` draws real buffer lines `──── Title ────…` to the window edge, with one empty line around them, in every view. Views render again on `WinResized` / `VimResized` (R6).
- **The question band (FR-004, FR-005):** adapters may report `turn`, the lines of the agent's last message (`claude` already finds it). The band covers the whole message, with no detection, at most `question_lines` (40) lines. `turn` is shown only: it is never stored, fingerprinted or sent to the judge (R5).
- **Help (FR-006–FR-009):** `?` opens a centred float, ` SpecForge help `, with the parts Quick start, Keys, Colours and Words; `]]` / `[[` jump between parts. The key list is built from the same tables as the hints. The README carries the same quick start (R8).
- **Rows in Herdr's terms (FR-010–FR-013, FR-016):** `workspace "<label>"` and `claude · tab 2 "stats impl" · working`. The tab name comes from the snapshot's `tabs[].label`, confirmed on an isolated Herdr 0.9.5. Raw IDs are dropped (R3, R4).
- **Styles (FR-011, FR-014, FR-029):** about 20 new named groups in `ui.lua`, with a `herdr` preset (Herdr's default `catppuccin` / `catppuccin-latte` values, matched by hand, since Herdr exposes no theme through its API) and a `colorscheme` preset (links only). Developer overrides win (R1, R2).
- **Key hints (FR-015):** `ui.keys` and one action vocabulary, `ui.ACTIONS`. Dialogs stay `vim.ui.select` (R7).
- **Judge block and audit (FR-017–FR-020):** `ui.wrap` gives hanging indents with nothing cut. The audit view reuses the inbox's styles and names the rule (R6, R11).
- **Where the judge runs (FR-021, FR-022):** a `.holder` JSON next to 014's lock (PID, `HERDR_PANE_ID`), read by every tab. The header says `judge: here (…)`, `in the <workspace> tab (…)` or `not started for …`. A `judge/` folder watch updates it (R9).
- **Shared decisions (FR-023–FR-026, D1):** a tab that is not the holder *follows* the holder through the audit records it already writes. That is the same restore path as after a restart: a `decision` record for the turn plus the question still on screen gives the item, with the holder's mark and proposal. Every key works in every tab, through the same send checks. Only the holder judges or sends automatically. No new storage (R10).
- **Built-in rules (FR-027, FR-028):** a `Built-in` part first in the rules view, and a quiet ` built-in` tag after S1 wherever it is named (R11).

**Spec notes at planning:** (1) A tab's name is on `tabs[].label`, not on the pane's `label` that the spec's planning check named (R3). (2) "From the question's first line" is read as the first line of the agent's question message, because, with no detection, the message's start is the nearest boundary the adapter knows (R5). (3) Raw IDs are dropped, not dimmed (R4). (4) `s` on a shared item skips in that tab only (R10). These are added to the spec's Assumptions; the stories and acceptance are unchanged.

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | Lua in Neovim 0.10+ (developed on 0.12.2), using `vim.uv`, extmarks (`line_hl_group`, inline `virt_text`) and floating windows. |
| **Primary Dependencies** | None new. Herdr 0.9.5: only the snapshot (`tabs[].number`, `tabs[].label`, `pane_count`), already read. No new Herdr method. |
| **Storage** | New: `judge/<sha>.holder` (JSON, 0600) next to 014's lock. Audit records: unchanged; read by following tabs. |
| **Testing** | New offline suite `tests/readable.lua` (U1–U20), added to `tests/offline.sh`. Existing suites updated where they assert old wording. Live: Q-live-019 in `tests/herdr_live.lua`. Dogfooding D1–D7. |
| **Target Platform** | macOS (primary) and Linux; Neovim with or without `termguicolors`; LazyVim. |
| **Project Type** | A Neovim plugin (`lua/specforge/`). |
| **Performance Goals** | A render at 120 columns stays under 20 ms for 10 projects and 30 features. A resize renders again after 50 ms of quiet. A follow costs one audit history read per change event (200 ms debounce), plus one every 3 s while pending. |
| **Constraints** | Marks only from SpecForge's layout (008 FR-010). Question and judge lines never cut (007, 008). One judge per project (014). Every send through `send_reply`'s checks with its audit record first. No hex value outside `ui.lua`. Tests never touch the maintainer's state or Herdr. |
| **Scale/Scope** | About 350 lines in `ui.lua` (presets, helpers, help page), 250 in `dashboard.lua` (rows, header, separators, resize), 250 in `inbox.lua` (band, judge block, follows), 60 in `judgelock.lua` (holder file), 40 in `adapters/claude.lua` (`turn`), 80 in `audit.lua`, 60 in `rules.lua`, 30 in `policy.lua` (judge lines through `ui.wrap`, rule tag), 20 each in `usage.lua`, `vocabulary.lua`, `reader.lua` (key hints); README; a test suite of about 600 lines. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass | Unchanged. The judge's reason and kind keep their `(derived)` labels. The band shows the agent's own words, unedited. |
| II: local-first | Pass | Unchanged. Nothing leaves the machine. |
| III: deterministic coordination | **Conditional:** another tab shows the holder's decisions | **Pass.** A follower shows a decision only from the holder's durable `decision` record of that exact completion, and only while its question is still on the screen. It drops the item on the same state transitions as any waiting item. Agent prose never establishes anything. |
| IV: bounded autonomy | **Conditional:** sending from a tab that did not judge | **Pass.** Sends from a follower are developer actions only (`t`, numbers, `y` after an explicit key press), through `send_reply` with every 006/007 check, recorded `authorized_by = developer` before sending. A follower never judges or sends automatically, so 014's single judge holds. |
| V: isolation and security | **Conditional:** a new state file | **Pass.** The holder file holds a PID, a pane ID and a path, mode 0600 in the 0700 state folder. No agent text is added to any file (FR-026): followers read the masked audit records that exist today. `turn` stays in memory. Tests use isolated folders and an isolated Herdr. |
| VI: evidence-based completion | Pass | U1–U20 and Q-live-019 map to FR-001–FR-032 and SC-001–SC-010 ([validation guide](quickstart.md)). SC-008 is checked by Review 1's verifier and SC-011 by the maintainer. Best-effort part: a tab name renamed by hand (spec, Assumptions). At most two reviews. |
| VII: replaceable integrations | **Conditional:** Herdr's colours and tab names | **Pass.** Tab names come from the published snapshot, validated live (Q-live-019). Herdr's colours are a hand-matched preset, not read from its private config. The `colorscheme` preset needs no Herdr at all, and the core works without Herdr. `turn` is an optional adapter field. |
| VIII: incremental delivery | Pass | No new module: helpers go in `ui.lua`, and following reuses the restore path. Dogfooded on SpecForge. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [UX design](design.md) · [Data model](data-model.md) · [UI contract](contracts/ui.md) · [Judge sharing contract](contracts/judge-sharing.md) · [Validation guide](quickstart.md)

```text
specs/019-readable-ui-and-help/
├── spec.md
├── plan.md
├── research.md
├── design.md            # UX design: tokens, wireframes, principles, self-review
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── ui.md
│   └── judge-sharing.md
├── checklists/requirements.md
└── tasks.md             # /speckit-tasks
```

### Source code (repository root)

```text
lua/specforge/
├── ui.lua              # presets (herdr, colorscheme) and ~20 new groups; separator(), wrap(), keys(), ACTIONS;
│                       #   band marks (line_hl_group + inline ▌); judge rule (inline │); help page float
│                       #   (replaces legend()); on_resize(buf, render) helper
├── dashboard.lua       # header via ui.keys; judge header line; separators Inbox/Projects/Messages;
│                       #   row grammar (workspace "<label>", tab N "<label>", no raw IDs); row styles;
│                       #   016–018 lines styled; `?` opens the help page; judge/ folder watch; resize
├── inbox.lua           # parts Question/Judge/Agent output; band over wparse.turn (question_lines);
│                       #   judge lines via ui.wrap, never cut; one key line via ui.keys; follows (R10):
│                       #   follow on a held-elsewhere project, audit folder watch, restore, shared flag
├── judgelock.lua       # holder file write/remove; holder(project) for readers
├── adapters/claude.lua # read_waiting(): also returns turn (the last message's lines)
├── policy.lua          # lines(): judge block through ui.wrap with labels; S1 built-in tag
├── audit.lua           # view: per-project separators, row styles, rule id on judge rows
├── rules.lua           # view: Built-in / All projects / <project> parts; built-in tag; ui.keys
├── usage.lua           # separators and ui.keys
├── vocabulary.lua      # ui.keys
└── reader.lua          # ui.keys for its hint line
README.md               # Quick start (same four steps) and key table from today's keys
tests/
├── readable.lua        # new: U1–U20
├── offline.sh          # runs readable.lua too
├── herdr_live.lua      # Q-live-019
└── inbox.lua, waiting.lua, sync.lua, judge_rules.lua, start_any.lua, …  # wording updated, not deleted
```

**Structure Decision**: the existing single-plugin layout. No new module: the new helpers belong with 008's styles in `ui.lua`, and following another tab's judge is a second entry into the inbox's existing restore path.

## Complexity Tracking

No violation to justify.
