# Verification: Explain highlighted text

## Implementer record (T001–T021)

**Tested state:** the implementation of T001–T021 on branch `009-describe-highlighted-text`, on top of `0eb2a41` (the 009 documents). Not yet committed.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2.

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/reader.lua` | 54 passed, 0 failed (46 earlier cases + P1–P8) |
| `tests/offline.sh` | probe blocked; observer 29, reader 54, agents 18, workspaces 14, inbox 10, waiting 13 passed |

**Requirement map:**

| Case | Covers |
| --- | --- |
| P1 | FR-001, SC-001: a multi-word highlight sends the whole phrase; word tooltip format kept |
| P2 | FR-002, FR-003, FR-005: passage request with the highlighted text (not widened), the touched sentences and the section only |
| P3 | FR-002, R2: a `V` highlight from a heading line explains the body only |
| P4 | FR-004, SC-002: cross-section, 6 sentences, more than 120 words, blockwise and heading-only highlights are refused with no request |
| P5 | FR-006, SC-004: saved passage offline after a restart; outdated after a sentence edit; `gK` replaces it |
| P6 | FR-007: vocabulary lists words only |
| P7 | FR-002 (brief), R6: brief passage across two content lines; reference list refused |
| P8 | FR-003, FR-008: passage validation |

**Design notes:**
- **Heading units.** `text.units_in_range` counts a heading unit only when the highlight lies wholly inside it. `K` on a heading word still gets a Feature 002 explanation, while a `V` highlight from the heading line explains the body (R2), and a heading with a blank line is refused as empty.
- **The existing US1 test changed.** It asserted that linewise and multi-sentence highlights are refused. Feature 009 replaces that behaviour, so those two assertions were removed. P2 and P3 cover the new behaviour. The blockwise refusal is still asserted.
- **Key hint (T020).** `M.KEY_HINT` (`K explain`) and `TEXT.brief_keys` do not say "word", so they are unchanged. The visual `K`/`gK` descriptions in the source view and in the brief window now say "explain selection or passage".
- **Brief linewise highlights.** A characterwise highlight that reaches into a line's reference list is refused, as in Feature 002. A `V` highlight in the brief is clipped to the item text instead: the item's number or bullet and its reference list are left out. Otherwise `V` in the brief would always be refused. A multi-line brief selection is built from each line's item text only.
- **The word limit** applies only to passages (2–5 sentences). A single long sentence keeps the Feature 002 word path, as before.

## Dogfooding (T022, SC-003)

On 2026-12-07 the maintainer dogfooded 009 in their own Neovim (LazyVim), with the plugin pointed at the 009 worktree. They explained about 10 passages, including some in the brief window, and reported that all were good: "it works perfectly".

| Finding | Outcome |
| --- | --- |
| Pressing `v` in the brief window opened which-key's `+Visual` hint popup, which closed on the next movement. | Not a SpecForge issue. which-key's default shows its popup at once for `v`, and waits for the next key only for `V` and Ctrl-v. It was fixed in the maintainer's own editor configuration (`defer` now includes `v`). No change to SpecForge. |

No SpecForge findings. SC-003 is met.

## Independent Review 1

**Reviewer:** an independent agent. It had no access to the implementer's reasoning and judged only against the 009 documents and the constitution. Its probes (`r1-009/probe.lua`, about 40 checks) ran in a session scratch folder with isolated XDG and HOME folders, a nonexistent Herdr socket and the fake provider only. There was no network access and the repository was left unchanged.

**State reviewed:** `1029a73`, clean tree. Runners, 2026-12-07 (all run by the reviewer):
- `tests/reader.lua`: 54 passed.
- `tests/offline.sh`: deny profile active; 29 + 54 + 18 + 14 + 10 + 13 passed.

**Requirements:**
- **Met:** FR-001 to FR-008, SC-001, SC-002 and SC-004. SC-003 is met by the maintainer's dogfooding (T022). The tooltip height cap holds (`lines = 15` gives height 11).
- **Partly met / not met:** none.
- **Checked and holding:**
  - multibyte edges;
  - exactly 5 sentences and exactly 120 words accepted, 6 and 121 refused;
  - a real restart, in a separate process, with a failing provider;
  - an edit outside the passage keeps it saved;
  - the same text in another section is not reused;
  - word and passage lookups are kept apart;
  - a forged data tag stays inside the hashed blocks;
  - a malformed provider note saves nothing;
  - `V` in the brief sends the item text only.

**Blockers:** none. **Should-fix:** none.

**Limitations:**
- **L1. A multi-sentence list item is one unit.** In `text.units_in_range`, a list item, table row or code block counts as one sentence unit (Feature 002 research). A highlight over two sentences inside one `- **FR-001** …` item therefore takes the word path: no notes, no limit, and the entry is listed in the vocabulary list. The brief window splits items, so it differs here.
- **L2. A misleading reason in the brief.** A highlight ending in the next line's number prefix is refused with "not a title, label, footer or reference list" instead of being clipped to the previous line. The refusal is safe.
- **L3. Markup inside a multi-line `V` passage stays in the selection text.** Inner list markers, code fences and table pipes are kept, because only the edges are clipped. The effect is cosmetic: the sentences block is clean.

**Notes:**
- **N1.** `validate_passage` accepts a missing `notes` as `{}` and silently drops extra fields inside a note. The schema has `additionalProperties: false` on notes.
- **N2.** An undetermined reply discards `meaning` and `notes` without checking their types. This matches the contract.
- **N3.** The cross-section check runs before the empty check, the other way round from R3's order. This is not observable as a problem.

**Fixes after Review 1** (2026-12-07, at the maintainer's go-ahead; L1, L3, N2 and N3 accepted, L1 as a follow-up):
- **L2.** A brief highlight over several lines that ends in the next line's number or bullet now ends at the previous line's item text and is explained (`reader.brief_explain`).
- **N1.** `validate_passage` now treats a missing `notes` and any extra field inside a note as `invalid result`, as the closed schema says.
- **Follow-up for L1:** split list items into sentences when deciding whether a highlight is a passage, without changing the Feature 002 word identity.
- **Tests:** P7 now also highlights from decision 1 to column 0 of decision 2 and expects the request `catalog within 5 s.`. Without the fix this case fails. P8 now also checks a missing `notes` and an extra note field. Runs: reader 54 passed; `tests/offline.sh` 29 + 54 + 18 + 14 + 10 + 13 passed.

## Independent Review 2

**Reviewer:** an independent agent, doing a confirmation-only review (constitution VI): it checked only the Review 1 fixes. Its probes ran on a scratch copy of `be2f38b` with isolated HOME and XDG folders, a nonexistent Herdr socket and the fake provider only. There was no network access and the repository was left unchanged.

**State reviewed:** `be2f38b`, clean tree. Runners, 2026-12-07:
- `tests/reader.lua`: 54 passed.
- `tests/offline.sh`: deny profile active; 29 + 54 + 18 + 14 + 10 + 13 passed.

**Fixes checked:**
- **L2: confirmed.** `brief_explain` moves the end of a multi-line highlight that stops in the last line's number prefix to the end of the previous item's text. The reference-list refusal still applies. The P7 regression check fails against the `1dab54e` `reader.lua`.
- **N1: confirmed.** A missing `notes` field and an extra note field are now `invalid result`. The P8 regression check fails against the `1dab54e` `provider.lua`.

**New problems caused by a fix:** none. In the brief window, a single-line `v` highlight, `V` over two decisions and a highlight that ends in a reference list all behave as before. Only the L2 case changed.

**Verdict:** accept.

## Maintainer decision

**Accepted** by the maintainer on 2026-12-07, after dogfooding (T022), Review 1 and Review 2. The final tested state is the commit that records this decision. These limitations and notes are approved:
- **Review 1 L1:** a multi-sentence list item, table row or code block is one unit. A highlight inside one item takes the word path. Follow-up: split items when deciding whether a highlight is a passage.
- **Review 1 L3:** markup inside a multi-line `V` passage stays in the selection text, because only the edges are clipped. This is cosmetic.
- **Review 1 N2 and N3:** an undetermined reply's fields are not type-checked, and the cross-section check runs before the empty check. Neither is a problem.
- **Dogfooding:** which-key's popup on `v` is editor configuration, not SpecForge.

VISION.md now lists 009 as done. Evidence Hooks is renumbered 010, and the 008 UX line is added to match the 008 branch. No third review. The branch is merged into `main`.
