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
