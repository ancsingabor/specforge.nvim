# Research note: SpecForge on the phone, through the Herdr TUI (input to slice 020)

Date: 2026-12-22. Status: desk research on Herdr 0.9.5 (the installed version)
from its docs and its source at tag `v0.9.5`, and on SpecForge's code after 019.
The maintainer then tried it on an Android phone with ConnectBot (results below).

Maintainer's decisions (2026-12-22): the phone job is answering waiting agents;
the phone is Android with an SSH app; the result is this note, then slice 020.

## Conclusion

No app, server or web page is needed. `ssh` to the Mac and `herdr` show the same
session, with SpecForge inside it. The maintainer could open the inbox, read it and
reply from the phone without trouble at 69 columns. The gaps found by reading the
code (half-height inbox, cut item rows, no taps) apply to narrower screens and were
not felt in this test.

## What Herdr 0.9.5 offers

| Feature | Detail | Source |
| --- | --- | --- |
| Access | `ssh` to the machine, then `herdr`; "without a mobile app or web dashboard" | how-to-work |
| One-column layout | At or below `ui.mobile_width_threshold` columns (default 64) | config reference |
| Header | Workspace, tab, agent counts, and a `switch` button that carries a mark when an agent is blocked | `mobile.rs` |
| Switcher | Tappable and scrollable: machines, agents, spaces, the tabs of the focused space only, and a menu | `mobile.rs` |
| Agent order | Follows `ui.agent_panel_sort`; `"priority"` is the attention queue | `mobile.rs`, default config |
| Notifications | A one-line banner at the bottom. `ui.toast.delivery` is `"off"` by default; `"terminal"` asks the outer terminal and works over SSH | `notifications.rs`, configuration |
| Several clients | A viewed tab takes the size of the client that last used it, so Neovim is resized when the developer changes device | configuration |

Limits:

- The docs mention no push notifications. Expect nothing while SSH is disconnected.
- The switcher's menu holds only Herdr's own entries (settings, keybinds, reload
  config, detach). Plugin actions are not in it, so SpecForge opens with
  `prefix+f`, or by tapping its tab once that exists.
- Sidebar row settings do not apply to the mobile view, so metadata tokens shown
  there do not appear on the phone.
- The docs do not say how plugin panes behave in the mobile layout, and do not
  mention touch. A tap counts only if the SSH app sends it as a mouse click.

This path is not `herdr --remote`: the client and the server both run on the Mac.
The 014 limitation (R9, remote sessions not checked) is unaffected.

## Herdr's own phone app does not fit

Herdr has a free official app for iPhone, iPad and Android
([herdr.dev/mobile](https://herdr.dev/mobile/)). Its FAQ says it does not work with
the Herdr TUI: it talks to herdr-core, so agents started in the TUI do not show up
on the phone. SpecForge's inbox, answering, judge and workspaces use the TUI only,
so slice 020 needs an SSH terminal app instead.

SSH apps on Android, checked in their repositories on 2026-12-22 (none tried):

| App | For | Against |
| --- | --- | --- |
| **ConnectBot** (proposed) | Apache-2.0, free, on Google Play, commits this week, custom key layouts | Sends no taps or scrolling to programs (open issues #2351, #2302, #757) |
| Termux (fallback) | Free, open source; its source sends taps as clicks and swipes as the wheel; OpenSSH package updated in December 2026 | Last stable app release 0.118.3 (2025-05-22); its README asks for maintainers and warns of instability on Android 12+; no support for OSC 9, 99 or 777 notifications |
| Moshi | Detects Herdr TUI sessions | Rejected by the maintainer: its Herdr features are paid |

SpecForge must not depend on a paid app for this path. With ConnectBot everything
is done with keys, so the P2 tap story would be dropped from slice 020.

## How SpecForge fits today, at about 40 columns

| Part | State |
| --- | --- |
| Question, judge text, status lines, key hints | Good. 019 wraps them; its D5 passed at about 45 columns. |
| Inbox window | Poor. `inbox.open_view` splits below the dashboard and gets about half of a short screen. |
| Inbox item rows | Poor. Agent, project, feature and age share one line; its end is cut with `…`. |
| Taps | None. No mouse mappings; the inbox selection does not follow the cursor. |
| Dashboard header and project rows | They run past the edge (known limit of 019, with its own follow-up). |
| The plugin's message popup | Poor. `bin/message` folds at 60. Herdr clamps the popup to the screen, which leaves 37 columns of 40, so words break. |

## Phone check (maintainer, 2026-12-22)

| # | Check | Result |
| --- | --- | --- |
| 1 | `ssh`, then `herdr`: layout, and `:echo &columns &lines` in Neovim | Works; the session is shared live with the Mac. Neovim has 69 columns and 26 lines (keyboard state and orientation not recorded). That is above Herdr's 64, so the one-column layout should not have been active; not confirmed. |
| 2 | Taps | Not tried. ConnectBot sends none (see above). |
| 3 | `Ctrl+b f` and the inbox | SpecForge opens; the inbox can be read to the bottom with the down arrow. |
| 4 | Notifications with `delivery = "terminal"` | Not tried. |
| 5 | Answer a waiting agent | "Reply is not annoying. It is visible, fine." |

Setup problems met: a mistyped address (shown as a timeout), and ConnectBot's
"Parancssor indítása" (start a shell session) was off.

**What this changes:** the inbox is usable on this phone as it is. The gaps listed
above for about 40 columns were not met at 69, so they are not yet a reason for a
slice. A 64-column limit would not even apply on this phone.

## Slice 020 as first proposed (before the phone check)

- **P1**: in a narrow or short Neovim the inbox takes all the height it can; `q`
  restores the layout. It stays a split, never in the dashboard's window.
- **P1**: nothing needed for a decision is cut; a narrow item takes two lines
  (mark, agent and age; then project / feature).
- **P2**: taps select an item, answer a choice line, or run a key hint. Every send
  keeps its Send / Cancel confirmation. Dropped if check 2 fails in Neovim.
- **P2**: the message popup folds to the real terminal width.
- **P3**: a "From your phone" section in `herdr-plugin/README.md`.

Out of scope: push services (they would send agent text to a third party), a web
or phone app, a phone redesign of the dashboard or reader, `herdr --remote`, and
`agent.view.set` (it would change the desktop's agent list too).

Open for the spec: what counts as small. Proposal: at most 64 columns, like
Herdr's default, or too few rows for a useful split; check 1 gives the row limit.

## Sources

- https://herdr.dev/llms-full.txt
- https://herdr.dev/mobile/ and https://getmoshi.app/compare/herdr-mobile (Moshi's own comparison)
- https://github.com/connectbot/connectbot and https://github.com/termux/termux-app
- https://github.com/herdrdev/herdr at `v0.9.5`: `src/client/shell/mobile.rs`,
  `global_menu.rs`, `notifications.rs` (same folder), `src/popup_size.rs`,
  `CHANGELOG.md`, and `how-to-work.mdx`, `configuration.mdx`, `plugins.mdx` under
  `docs/next/website/src/content/docs/`
- `herdr --default-config` (0.9.5)
- [019's verification](../../specs/019-readable-ui-and-help/verification.md) (D5, known limits)
