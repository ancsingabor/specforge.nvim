# Validation guide: Human Inbox

These checks prove the slice works end to end. Details are in the [contracts](contracts/) and the [data model](data-model.md). Lean budget: one suite, one live check, dogfooding, and at most two reviews (constitution VI).

## Prerequisites

- Neovim 0.12.2 and macOS, with Herdr 0.9.5 installed for Q-live-006 and dogfooding.
- Tests use the fake Herdr server, synthetic screens, and an isolated `HOME`/`XDG_STATE_HOME`, so the audit files go to a temporary folder. They never use the maintainer's real Herdr session or state.

## Suites

```sh
tests/offline.sh        # observer, reader, agents, workspaces, and now inbox, with no network
tests/herdr_live.sh     # Q-live (004), Q-live-005, and now Q-live-006, on an isolated headless Herdr
```

## `tests/inbox.lua`

| ID | Scenario | Expected | Covers |
| --- | --- | --- | --- |
| I1 | Two projects. Three agents become blocked with a choice screen, a line screen and an unknown screen; then one goes idle. | The inbox section and view list exactly the blocked agents with every FR-001 field, oldest first. The idle one goes within 2 s, also while the inbox view is open in its split. | FR-001, FR-002, SC-001, US1 |
| I2 | Open each item | The question, the choices and 15 lines of sanitized context are shown. After the test, no file under the state folder contains any context line. | FR-003, FR-010 |
| I3 | Answer the choice item with `2`, Send, and the line item with `t`, text, `<CR>`, Send. Then cancel on a third. | Each target pane's `pane.send_input` log holds exactly the adapter's steps. Every other pane's log is empty. The cancel sends nothing and records nothing. The keystroke counts are ≤ 3 plus the text. The two answers are repeated 10 times each. | FR-004, FR-005, SC-002, SC-004, US2 |
| I4 | Between opening an item and confirming, script each change in turn: unblocked, `state_change_seq` bumped, `terminal_id` changed, pane closed, screen shows another question, Herdr stopped. Then script a spinner-only change. | Each change: nothing sent, the right notice, and a `refused` record with the right reason. The spinner-only change does send. | FR-005, SC-003 |
| I5 | Send while the fake agent stays blocked (`confirm_ms` = 300 in the test). Then send to one that unblocks. | The first gives `not_confirmed` and the notice with "open the pane", with no resend. The second gives `confirmed`. | FR-006, US2.4 |
| I6 | Agent kind with no adapter; the `claude` preset turned off; a screen the `line` preset does not understand; an adapter that raises; an adapter returning `\n` in text, an unknown key or 5 steps | Only "open the pane" and "skip" are offered. Unsafe steps are refused and recorded. Nothing is sent. | FR-007, FR-012, SC-006, R6 |
| I7 | `s` on the first of two items, then the agent asks a new question. `f` on the second. | The skipped item moves last, marked `~`. The new question is not skipped, also when it arrives without a state change or any Herdr event (within 2 s). `f` sends only `pane.focus`. | FR-008, US3 |
| I8 | Screens containing a fake `ghp_…` token, an `api_key=…`, a PEM block and an escape sequence, a question longer than 500 characters, a typed answer containing a token; the audit folder made read-only; the audit view filtered by project and feature | Every sent or refused answer has one entry with all fields. No secret or escape code is in any file. The 500-character cut sets `shortened`. A read-only folder sends nothing and gives the notice. The filters show only matching entries. | FR-009, FR-010, FR-011, SC-005, US4 |
| I9 | Herdr not running | The inbox shows 004's reason, and the audit view still opens. The 001–005 suites pass unchanged in `tests/offline.sh`. | FR-014 |
| A1 | `claude` and `line` presets on synthetic screens: a permission menu, a multiple-choice question with "Type something", `[y/n]`, a plain question, a spinner line, and a screen with no question | The parses and steps are as in the [adapter contract](contracts/adapter.md). Unknown screens give `understood = false`. | FR-007, FR-012 |

## Q-live-006 (`tests/herdr_live.lua`)

On an isolated headless Herdr 0.9.5, `tests/fixtures/fake_agent.sh` runs in a new workspace. It reports `blocked`, prints `Do you want to proceed? [y/n]` and reads one line. Expected results:

1. **Before answering:**
   - The snapshot shows `blocked`, with a `state_change_seq` and a `terminal_id`.
   - `pane.read` (`visible`) contains the question.
   - `agent.prompt` gives `agent_blocked`.
   - `pane.send_keys` with an unknown key gives `invalid_key`.
   - `pane.send_input` to a missing pane gives `pane_not_found`.
2. **Answering:** `pane.send_input {text="y", keys={"Enter"}}` returns `ok`. The agent prints `GOT:[y]`, goes `idle`, and `state_change_seq` has gone up.

## Dogfooding (SC-007, the maintainer)

1. Open the dashboard with agents on two SpecForge features, one of them using the agent kind you normally use.
2. Make one agent ask a multiple-choice question, and one hit a permission prompt for a command not yet allowed.
3. Watch the `Inbox (N)` section appear. Press `i`, read the question and context, and answer one by number. Answer one free-text question with `t`, either through the "type something" option or with a `line`-mapped agent.
4. Press `L`, check the two entries, and filter by the feature with `L` on its dashboard row.
5. Meet one prompt that falls back to "open the pane", and use `f`.
6. Record any key sequence the `claude` preset gets wrong (R4) as a finding. Fix it, or accept it as a limitation.
