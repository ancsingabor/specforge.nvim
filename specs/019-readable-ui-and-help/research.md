# Research: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [Plan](plan.md) · [UX design](design.md)

## R1. Herdr's theme colours: read or matched by hand (FR-011, FR-016)

**Probe** (isolated `herdr server` 0.9.5 under a temporary `HOME`, 2026-12-21): the socket API's snapshot has no colour or theme field, and `herdr api schema` names none. Herdr's colours live only in its `config.toml`: `[theme] name = "catppuccin"` (the default), `dark_name` / `light_name` with `auto_switch`, built-in themes (`catppuccin`, `catppuccin-latte`, `tokyo-night`, `dracula`, `nord`, `gruvbox`, `one-dark`, `solarized`, `kanagawa`, `rose-pine`, `vesper`, …), and `[theme.custom]` tokens: `accent`, `panel_bg`, `sidebar_bg`, `active_row_bg`, `selection_bg`, `surface0`, `surface1`, `surface_dim`, `overlay0`, `overlay1`, `text`, `subtext0`, `mauve`, `green`, `yellow`, `red`, `blue`, `teal`, `peach`.

**Decision**: match by hand. SpecForge ships a `herdr` preset whose values come from Herdr's default theme (`catppuccin` for a dark background, `catppuccin-latte` for a light one). SpecForge does not read Herdr's `config.toml`.

**Rationale**: the config file is not a published interface, so reading it would break constitution VII. Its format may change, and custom tokens may override the theme only in part. A preset is "a default only", which VII allows. A developer whose Herdr uses another theme overrides the named groups, or picks `preset = 'colorscheme'` (R2).

**Alternatives considered**: (a) reading `config.toml` was rejected (VII, and the file can be edited at any time); (b) asking Herdr upstream for a theme API is noted as a possible later improvement, not this slice.

## R2. Named styles: two presets, one table (FR-010, FR-011, FR-014, FR-029)

**Decision**: every new style is a named group in `ui.lua`, defined with `default = true` and defined again on `ColorScheme`, as 008's groups are. The defaults come from a preset chosen by `vim.g.specforge.ui.preset`:

- `'herdr'` (the default): hex colours from Herdr's default theme, used when `termguicolors` is on. Without `termguicolors`, each group falls back to the link that `'colorscheme'` uses.
- `'colorscheme'`: links to standard groups only (`Title`, `Directory`, `Function`, `Type`, `Special`, `DiagnosticOk`, …), so the developer's colourscheme decides.

A developer's own definition of a group always wins (the 008 rule: a group that is not empty, and not what SpecForge last set, is left alone). The full table of groups, their roles and both presets' defaults is in [contracts/ui.md](contracts/ui.md).

**Rationale**: the spec asks for "Herdr-like by default", "configurable" and "core tool-agnostic" all at once. The preset table keeps Herdr's look in one replaceable table: nothing outside `ui.lua` knows a hex value.

**Alternatives considered**: hex values in every module were rejected because they could not be overridden in one place. Links only, with no Herdr preset, would leave rows looking different from Herdr, against P3.

## R3. A tab's visible name (FR-012, FR-016)

**Probe** (same isolated server): `herdr tab create` and then `herdr tab rename w1:t2 "stats impl"`. The snapshot's `tabs[]` carries `tab_id`, `workspace_id`, `number`, `label`, `pane_count`, `focused` and `agent_status`. An unrenamed tab has `label = "<number>"` (`"1"`). After the rename, `label = "stats impl"` and `number = 2`. A pane's own record has `tab_id` and no label. Workspaces carry `number` and `label` too.

**Decision**: a pane's tab is `tabs[]` where `tab_id == pane.tab_id`. The row shows `tab <number>`, followed by ` "<label>"` when the label is not empty and differs from `tostring(number)`. The label is cleaned (`agents.sanitize`, 40 characters at most). Raw workspace and pane IDs are dropped from the rows (R4).

**Correction to the spec's planning note**: the name is on the tab (`tabs[].label`), not on the pane's `label` that 014 uses for `SpecForge`. A rename in the Herdr TUI goes through the same server as the CLI rename. Dogfooding confirms it with a hand rename (quickstart D2), and Q-live-019 checks the CLI rename on every Herdr upgrade.

**Alternatives considered**: the pane label was rejected, since it does not change when a tab is renamed. A tab's position counted by SpecForge was also rejected, since Herdr already gives `number`.

## R4. Herdr's visible terms on feature rows (FR-012, FR-013)

**Decision**: the Workspace row reads `workspace "<label>"`, followed by `· <worktree>` and `· complete` or `· missing: …` as today. The `w1H` ID is dropped. An agent row reads `<name> · tab <n> ["<tab label>"] · <state>`, followed by the placement tag (`[by tag]`) and the existing suffixes. When the tab has more than one pane, ` · <k> panes` follows the tab, so a split is not mistaken for two tabs. The raw pane ID (`w1H:p2`) is dropped from rows. It stays available where it is needed: `f` focuses the pane, and the audit records keep it.

**Rationale**: Herdr shows workspaces in its sidebar and tabs in its top bar, and never shows IDs. Dropping the IDs, rather than dimming them, gives the shortest rows, and narrow windows need that.

**Alternatives considered**: dimmed IDs at the end of the row. They were rejected because they still take width, and no key needs them on screen.

## R5. The question band: what "to the end of the turn" covers (FR-004, FR-005, clarification 1)

**Today**: the `claude` adapter's `read_waiting` finds the agent's last message (from its last `⏺` marker down to the input box). It takes that message's **last paragraph** as the question, and only if a line there ends in `?`. In the 003 clarify turn, the last paragraph was the instruction "You can reply with a letter…": the options table and the recommendation sat above it, in the same message, and were shown dim under "Recent output".

**Decision**: an adapter may also report `turn`, the lines of the agent's last message, which the `claude` adapter already computes. The band covers the whole `turn`: every line of the agent's last message down to the end of the turn. No line is chosen by its content, so there is no detection (clarification 1). Agent output before that message keeps the agent-output style under `──── Agent output ────`. If the message is longer than `inbox.question_lines` (default 40), the band covers its last 40 lines, and one SpecForge line says `… 12 earlier lines of this message are under Agent output`. For a turn whose question only the judge found, the band covers the `claude` adapter's `turn` when it has one; otherwise it covers the judge's question text. Adapters without `turn` (generic, line) band the question as today.

`turn` is only shown, never stored. It does not enter the waiting fingerprint (`waiting_fingerprint` keeps using `question`), the audit record or the judge input. The screen check before a send is unchanged.

**Why "the agent's last message"**: with no detection, the start of the band has to be a structural boundary that the adapter already knows, and the start of the message is the nearest one above the options. The spec's "the question's first line" is read as "the first line of the agent's question message". This is added to the spec's Assumptions.

**Alternatives considered**: banding from the adapter's question paragraph was rejected, since it misses the options above it, which is exactly P9. Detecting option lines was rejected by clarification 1.

## R6. Separators, wrapping and resizing (FR-001, FR-002, FR-017, edge cases)

**Decision**:

- A separator is a real buffer line, `──── <Title> ` followed by `─` up to the window width minus one, drawn by `ui.separator(title, width)`. The title is in `SpecForgeSection` and the rule characters in `SpecForgeRule`. In windows narrower than the title plus 6, the title is cut at a word boundary with `…`; below 12 columns the line is the rule alone. One empty line goes before and after each separator. A separator at the top of a view has no empty line above it.
- Wrapping is done by SpecForge, not by Neovim's soft wrap: `ui.wrap(text, width, first_prefix, hang_prefix)` splits at spaces, and splits a word only when the word alone is longer than the room. Questions, judge lines and facts all use it. Every view window sets `nowrap` locally, so global `wrap`, `linebreak`, `showbreak` or `breakindent` settings (LazyVim or other setups) change nothing.
- Views render again on `WinResized` and `VimResized` (debounced to 50 ms) when their window's width changed, so separators and wrapping always fit. The dashboard keeps its row cut with `…` for long project and feature rows, as today. The question lines and judge lines are never cut (FR-017, FR-031): the final "cut every line" loop in the inbox view skips lines marked `whole`.

**Rationale**: real lines are what tests compare (`nvim_buf_get_lines`), and they copy as they look. SpecForge's own wrap is identical in every setup, and the hanging indent is exact.

**Alternatives considered**: `virt_lines` separators were rejected because tests cannot see them, and `j`/`k` and copying behave differently around them. Window-local soft wrap with `breakindent` was rejected because 007 already hand-wraps the question, and two wrap systems in one view would disagree at the edges.

## R7. Key hints: one helper (FR-015)

**Decision**: `ui.keys(list, width)` takes `{ {'t', 'reply'}, {'y', 'accept'}, … }` and returns lines plus marks. Each hint is `[key] action`, hints are two spaces apart, the `[key]` part is in `SpecForgeKey` and the action in `SpecForgeKeyAction`. Hints wrap only between hints, never inside one. One vocabulary table (`ui.ACTIONS`) gives the word for each action and is used by every view: `reply`, `accept`, `rule`, `skip`, `pane`, `audit`, `close`, `move`, `select`, `answer`, `open`, `refresh`, `help`, … (the full table is in [contracts/ui.md](contracts/ui.md)). `Keys: t reply · m save as rule` goes away.

**Dialogs**: the confirmations (`Send` / `Cancel`, `Start agent`, `Save anyway`, `Send '<reply>' to … now?`) stay on `vim.ui.select`. Their look belongs to the developer's UI plugin (for example snacks or dressing in LazyVim), and SpecForge keeps only their words.

## R8. The help page (FR-006–FR-009)

**Decision**: `?` opens a centred floating window, at most 84 columns wide and 90% of the editor's height, with a rounded border (`SpecForgeHelpBorder`) and a title that says what the page is: `SpecForge help`. Its buffer has four parts, each under a separator: **Quick start**, **Keys**, **Colours** and **Words**. The cursor starts on the first line. `q`, `?` and `Esc` close it, `]]` and `[[` jump between parts (the familiar section-jump keys), and the page is read-only. The key list is built from the same `ui.ACTIONS` table and each view's hint list, so it cannot drift from the hints. The README's quick start and key table are checked against the page by a test (U14).

**Rationale**: a float keeps the dashboard visible behind it, as the legend float does today, and it scrolls. Fixed parts with jump keys are enough: folds would hide the keys that new users need.

**Alternatives considered**: a split buffer like the audit view was rejected, because help is a quick look, not a workspace. Folds per part were rejected because they add state and an extra key to learn.

## R9. Where the judge runs (FR-021, FR-022)

**Today**: the lock `judge/<sha256(project)>.lock` holds only the holder's PID, and other Neovims have no way to name that holder's tab.

**Decision**: next to the lock, the holder writes `judge/<sha>.holder` (mode 0600, written atomically through a temporary file and a rename) as JSON: `{pid, pane_id, project, time}`. `pane_id` is the holder's own `HERDR_PANE_ID` (null outside Herdr). The lock file and its format are unchanged, so 014's readers keep working. A reader trusts the holder file only when its `pid` equals the lock's PID and that process is alive.

- In the holder's tab, the header line reads `judge: here (show for specforge, auto for sf-pomo)`.
- In another tab, it reads `judge: in the specforge tab (show for specforge)`, where `specforge` is the label of the workspace holding `pane_id` in this tab's own Herdr snapshot. When the pane cannot be found (outside Herdr, or the snapshot is old), it reads `judge: in another SpecForge (PID 4242)`.
- A project with the judge on whose lock is not taken yet reads `judge: not started for X (starts at the next finished turn)`. The lock is still taken lazily, as in 014. With the judge off for every project, there is no judge part.
- Projects are grouped: `judge: here (show for a) · in the bibref tab (auto for b)`. The line is wrapped with `ui.wrap`.
- **Updates**: a watch on the `judge/` folder (`vim.uv` fs_event, debounced to 200 ms, as 016's registry watch is) renders the header again. `r` and showing the tab again re-read it too. The holder file is removed when the lock is released.

## R10. Sharing the judge's decisions with the other tabs (FR-023–FR-026, D1, clarification 2)

**Today**: the holder appends every decision (`type = 'decision'`, with the masked question, `agent.pane_id`, `agent.completion` and the `judge` table) to the project's audit file before it shows it. After a restart, `policy.judge_turn` finds such a record by completion (`history_of(it).decided`) and lists the item with that decision (`status = 'restored'`), provided the question is still on the screen (`on_screen`). The other Neovims return early in `judge_on` (not the holder) and hide any turn the adapter did not recognise.

**Decision**: a Neovim that is not the holder follows the holder through the same audit records. No new file or channel is added.

1. When a turn ends in a pane whose project has the judge on but is held elsewhere, and the adapter did not recognise the turn, the inbox registers a **follow** for (pane, completion) and checks the audit history right away.
2. If a `decision` record for that completion exists, with outcome `proposed` or `asked`, and its question is still on the screen, the item is listed through the existing restore path (`policy.restore`), with `wparse.source = 'judge'` and `shared = true`. Its mark, its judge block and its proposal are the holder's.
3. While follows are pending, the Neovim watches the audit folder (fs_event, 200 ms debounce) and checks again on every change. It also checks every 3 s on the inbox tick, as a fallback (one history read per pending follow). A new record for the same completion, such as a re-judge after a rule change, replaces the shown decision.
4. When a follower takes the lock, its shown items stay listed as restored items until their turn ends (spec User Story 4, scenario 7); pending follows end. A registry change that places agents in a newly known project starts follows for their finished turns (spec edge case). A follow ends, and its item leaves, under the existing rules: the pane works, blocks or ends, or a new completion appears. An item answered in any tab leaves every tab, because the agent starts working.
5. Every key works on a shared item (clarification 2): `t`, `1`–`9` and `y` go through `send_reply` with every 006/007 check (state, completion, screen check, an audit record before sending), recorded as `authorized_by = developer`. `y` sends the holder's proposal (the record's `proposal`). `m` opens the save flow (018). `s` skips in this tab only: skip is a view state and sends nothing. `f` focuses the pane.
6. Only the holder judges or sends automatic replies. A follower never calls the judge (`judge_on` stays nil), so FR-025 holds by construction.

**Rationale**: the audit record is already the holder's durable, masked statement of its decision (constitution IV), and the restore path already turns a record into an item. Reusing both means no new storage (FR-026: nothing is written that is not written today), and one code path for "a decision made elsewhere": made before a restart, or made in another tab.

**Alternatives considered**: (a) a separate shared items file was rejected, because it duplicates the audit, and its masking and cleanup would have to be built again; (b) Herdr metadata on the pane was rejected, because it publishes SpecForge's internal state to every Herdr client; (c) every tab judging was rejected, because 014 D3 exists to stop exactly that.

## R11. Audit and rules views (FR-019, FR-020, FR-027, FR-028)

**Decision**: audit rows keep their text, plus `· <rule id>` on judge-sent replies and on decisions that name a rule. The rule ID comes from `judge.rule.id`, or from `authorized.rule.id` for a "Send now" from 018. Marks: the question in `SpecForgeQuestion` (the band style without the bar), the reply in `SpecForgeReply`, `judge` and `auto` in `SpecForgeJudge`, `confirmed` in `SpecForgeOk`, and `not confirmed` and `refused` in `SpecForgeWarn`. A built-in rule ID (S1) is followed by a dim ` built-in` tag in `SpecForgeBuiltin` wherever a rule is named: in rules, audit, the inbox judge line and the dashboard's "Judge replied … with S1". The rules view groups its rules under `──── Built-in ────`, `──── All projects ────` and `──── <project> ────`, in that order.

## R12. Testing

- A new offline suite `tests/readable.lua` (U1–U20, [quickstart](quickstart.md)) renders each view headless at widths 120, 60 and 40, and checks lines and extmarks (`nvim_buf_get_extmarks` with details): separators, styles, key hints, wrapping, the help page, the judge header, and the following of shared decisions across two Neovim processes that share one isolated state folder (the second one started by `vim.system`, as 016's sync suite does).
- Existing suites keep passing. Their assertions on old wording (`Keys: …`, `Workspace w1H`, `Agent claude (pane …)`, `Recent output (not stored)`) are updated, not deleted (FR-032).
- Live: `Q-live-019` in `tests/herdr_live.lua` checks R3 on the installed Herdr, covering the default `label` and the label after `tab rename`.
- Dogfooding: colours side by side with Herdr, a hand rename of a tab, two tabs with the judge, and the 003-like clarify turn.
