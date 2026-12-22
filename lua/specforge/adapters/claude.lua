-- Claude Code adapter preset (Feature 006, research R4, contracts/
-- adapter.md). On by default for agent kind "claude"; turn it off with
-- vim.g.specforge = { inbox = { adapters = { claude = false } } }.
-- Best-effort (FR-012): it reads a numbered choice menu at the bottom of
-- the screen (a permission prompt or a multiple-choice question) and the
-- question above it. Anything else is not understood, and the item falls
-- back to "open the pane". Pure Lua, no I/O.
-- Feature 007 (research R4) adds the waiting functions: the assistant
-- message (from its ⏺ marker) above the input box at the bottom is waiting
-- when its last paragraph asks something. Best-effort (FR-003).
-- Feature 008 (research R4, R5) adds the start line: the text typed, not
-- submitted, into a new agent started with `n` -> "Start with agent", and
-- start_ready(screen), which says yes only to an empty input box with no
-- menu, so a digit is never typed into a menu (the folder-trust menu
-- answers a number key at once).
-- Feature 018 (research R8) adds input_box(screen, ansi): 'empty', 'text'
-- or 'unknown', given to the judge as a fact it trusts over its own reading,
-- and checked before any reply is sent (dogfooding D1).
local M = { name = 'claude' }

-- {name} is the feature name. The trailing space is kept, so the
-- developer's description follows directly.
M.start_line = '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/{name} '

M.BOTTOM = 12 -- the menu's last option must be within this many lines of the bottom
M.MAX_QUESTION = 6

local BOX = { '│', '╭', '╮', '╰', '╯', '─', '┃', '━', '┌', '┐', '└', '┘' }

local function strip_box(s)
  for _, ch in ipairs(BOX) do
    s = s:gsub(vim.pesc(ch), ' ')
  end
  return vim.trim(s)
end

local function is_border(raw)
  return raw:find('╭', 1, true) or raw:find('╰', 1, true) or raw:find('───', 1, true) or raw:find('━━━', 1, true)
end

-- Characters a horizontal rule is drawn with.
local RULE = { '─', '━', '╌', '╍', '┄', '┅', '┈', '┉', '═', '-', '=', '_', '·', ' ' }

--- Whether a line is only a rule.
local function is_rule(s)
  for _, ch in ipairs(RULE) do
    s = s:gsub(vim.pesc(ch), '')
  end
  return s == ''
end

--- The number and label of an option line ("❯ 1. Yes", "  2. No"), or nil.
local function option(raw)
  local s = strip_box(raw)
  local cursor = false
  if s:sub(1, #'❯') == '❯' then
    s, cursor = s:sub(#'❯' + 1), true
  elseif s:sub(1, 1) == '>' then
    s, cursor = s:sub(2), true
  end
  local n, label = s:match('^%s*(%d)%.%s+(.+)$')
  if n then
    return n, vim.trim(label), cursor
  end
end

local CHECKBOX = { '[ ]', '[x]', '[X]', '[✓]', '[✔]', '☐', '☑', '☒', '◻', '◼' }

--- Whether an option label starts with a check box.
local function is_checkbox(label)
  for _, b in ipairs(CHECKBOX) do
    if label:sub(1, #b) == b then
      return true
    end
  end
  return false
end

local function not_understood()
  return { understood = false, question = '', choices = {}, free_text = false }
end

function M.read(screen)
  local bottom = #screen
  while bottom > 0 and vim.trim(screen[bottom]) == '' do
    bottom = bottom - 1
  end
  -- The last option line near the bottom.
  local last
  for i = bottom, math.max(1, bottom - M.BOTTOM + 1), -1 do
    if option(screen[i]) then
      last = i
      break
    end
  end
  if not last then
    return not_understood()
  end
  -- Walk up through options n, n-1, …, 1 (description lines may sit between).
  local n = tonumber((option(screen[last])))
  local found, first = {}, nil
  local want = n
  local i = last
  local gap = 0
  local has_cursor = false
  while i >= 1 and want >= 1 do
    local num, label, cursor = option(screen[i])
    if num then
      if tonumber(num) ~= want then
        return not_understood()
      end
      has_cursor = has_cursor or cursor
      found[want] = { id = num, label = label }
      first = i
      want = want - 1
      gap = 0
    else
      gap = gap + 1
      if gap > 2 or vim.trim(screen[i]) == '' then
        break
      end
    end
    i = i - 1
  end
  -- A menu has its cursor (❯) on one option; a plain numbered list in the
  -- output does not (Review 1 L1).
  if want ~= 0 or not first or not has_cursor then
    return not_understood()
  end
  -- The question: non-empty lines above the menu, up to a blank line or a
  -- box border, at most 6. Rule lines and "Tip:" lines are left out. A
  -- permission prompt ("Do you want to …?") reads on past blank lines up to
  -- its border, so the command it asks about is part of the question
  -- (dogfooding 006 F2).
  local q = {}
  local permission = false
  for j = first - 1, 1, -1 do
    local raw = screen[j]
    if is_border(raw) then
      break
    end
    local s = strip_box(raw)
    if s == '' then
      if #q > 0 and not permission then
        break
      end
    elseif not is_rule(s) and not s:match('^Tip:') then
      table.insert(q, 1, s)
      if #q == 1 and s:match('^Do you want to .*%?$') then
        permission = true
      end
      if #q == M.MAX_QUESTION then
        break
      end
    end
  end
  if #q == 0 then
    return not_understood()
  end
  -- A multi-select menu ("[ ] Apple"): a number key only ticks a box, so
  -- the inbox does not answer it; the developer opens the pane
  -- (dogfooding 006 F5).
  for k = 1, n do
    if is_checkbox(found[k].label) then
      return not_understood()
    end
  end
  local choices, free = {}, false
  for k = 1, n do
    choices[k] = found[k]
    local l = found[k].label
    -- Only "Type something": an option such as "Other approach" answers
    -- at once when its number is pressed (Review 1 L2).
    if l:match('[Tt]ype something') then
      free = { multiline = false }
    end
  end
  return { understood = true, question = table.concat(q, '\n'), choices = choices, free_text = free }
end

local function free_option(parse)
  for _, c in ipairs(parse.choices or {}) do
    if c.label:match('[Tt]ype something') then
      return c.id
    end
  end
end

function M.deliver(parse, answer)
  -- R4, confirmed in dogfooding (T032, Claude Code 2.1.335): a number key
  -- alone answers; "Type something" takes its number, the text, then Enter.
  if answer.kind == 'choice' then
    return { { keys = { answer.id } } }
  end
  local id = free_option(parse)
  if not id then
    return nil, 'this menu takes no free text'
  end
  return { { keys = { id } }, { text = answer.text }, { keys = { 'Enter' } } }
end

---------------------------------------------------------------------------
-- Waiting (Feature 007)
---------------------------------------------------------------------------

local MESSAGE = '⏺'
-- Status lines Claude Code prints between a message and the input box.
local STATUS = { '✻', '✽', '✶', '✳', '✢', '⎿' }

local function starts(s, prefix)
  return s:sub(1, #prefix) == prefix
end

local function is_box_line(raw)
  local s = vim.trim(raw)
  return s ~= '' and (is_border(raw) ~= nil or is_rule(s))
end

--- A prompt line of the input box: "> …" or "❯ …", inside │ borders or not.
local function is_prompt(raw)
  local s = vim.trim(raw)
  if starts(s, '│') then
    s = vim.trim(s:sub(#'│' + 1))
  end
  return starts(s, '>') or starts(s, '❯')
end

local function asks(s)
  s = vim.trim(s):gsub('["\'%)%]]+$', '')
  return s:sub(-1) == '?'
end

function M.read_waiting(screen)
  local no = { waiting = false, question = '' }
  -- A numbered choice menu is a blocked prompt (006), never waiting.
  if M.read(screen).understood then
    return no
  end
  local bottom = #screen
  while bottom > 0 and vim.trim(screen[bottom]) == '' do
    bottom = bottom - 1
  end
  -- The input box: its prompt line within the last lines, a rule or box
  -- border just above it.
  local prompt
  for i = bottom, math.max(1, bottom - M.BOTTOM + 1), -1 do
    if is_prompt(screen[i]) then
      prompt = i
      break
    end
  end
  if not prompt then
    return no
  end
  local top
  for i = prompt - 1, math.max(1, prompt - 3), -1 do
    if is_box_line(screen[i]) then
      top = i
      break
    end
  end
  if not top then
    return no
  end
  -- The assistant message above the box, from its last ⏺ marker.
  local start
  for i = top - 1, 1, -1 do
    if starts(vim.trim(screen[i]), MESSAGE) then
      start = i
      break
    end
  end
  if not start then
    return no
  end
  -- The message's own lines are indented; the first non-blank line at the
  -- left edge after it is Claude Code's UI (a "✻ Worked for …" status, a
  -- "※ recap" written a while after the turn: dogfooding finding D3).
  local stop = top - 1
  for i = start + 1, top - 1 do
    local raw = screen[i]
    if vim.trim(raw) ~= '' and not raw:match('^%s') then
      stop = i - 1
      break
    end
  end
  local msg = {}
  for i = start, stop do
    local s = strip_box(screen[i])
    if i == start then
      s = vim.trim(s:sub(#MESSAGE + 1))
    end
    local status = false
    for _, g in ipairs(STATUS) do
      status = status or starts(s, g)
    end
    if not status and not (s ~= '' and is_rule(s)) then
      msg[#msg + 1] = s
    end
  end
  while #msg > 0 and msg[#msg] == '' do
    table.remove(msg)
  end
  -- The last paragraph: the non-empty lines after the last blank line.
  local para = {}
  for i = #msg, 1, -1 do
    if msg[i] == '' then
      break
    end
    table.insert(para, 1, msg[i])
  end
  local waiting = false
  for _, l in ipairs(para) do
    waiting = waiting or asks(l)
  end
  -- Feature 019 (research R5): `turn` is the whole message, shown as the
  -- question band (also when only the judge finds the question). It is
  -- display only: never stored, fingerprinted or sent to the judge.
  if not waiting then
    return { waiting = false, question = '', turn = msg }
  end
  para = vim.list_slice(para, math.max(1, #para - M.MAX_QUESTION + 1))
  return { waiting = true, question = table.concat(para, '\n'), turn = msg }
end

-- Feature 018 dogfooding D1: Claude Code shows a dimmed suggested prompt
-- (SGR 2, faint) in an empty input box; the plain text cannot tell it from
-- typed text. Text of a line with its colour codes: all of it, or only
-- what is not dimmed.
local function sgr_text(raw, skip_dim)
  local out, dim, i = {}, false, 1
  while i <= #raw do
    local _, e, params = raw:find('^\27%[([%d;:]*)m', i)
    if e then
      -- Semicolons separate parameters; a colon group (ITU form, e.g.
      -- 38:2::r:g:b) is one parameter: only its first number counts
      -- (Review 1 N1).
      local p = params == '' and { '0' } or vim.split(params, ';', { plain = true })
      local k = 1
      while k <= #p do
        local n = tonumber((p[k]:match('^[^:]*'))) or 0
        local colon = p[k]:find(':', 1, true) ~= nil
        if n == 0 or n == 22 then
          dim = false
        elseif n == 2 then
          dim = true
        elseif (n == 38 or n == 48 or n == 58) and not colon then
          local mode = tonumber(p[k + 1])
          k = k + (mode == 2 and 4 or (mode == 5 and 2 or 0))
        end
        k = k + 1
      end
      i = e + 1
    else
      local _, e2 = raw:find('^\27%[[0-?]*[ -/]*[@-~]', i)
      if e2 then
        i = e2 + 1
      elseif raw:sub(i, i) == '\27' then
        i = i + 2
      else
        local ch = raw:match('^[%z\1-\127\192-\253][\128-\191]*', i) or raw:sub(i, i)
        if not (skip_dim and dim) then
          out[#out + 1] = ch
        end
        i = i + #ch
      end
    end
  end
  return table.concat(out)
end

--- The typed content of a prompt line: no box, no marker, no no-break
--- spaces; '' for none or for the dimmed 'Try "…"' suggestion.
local function prompt_content(line)
  local s = vim.trim((strip_box(line):gsub('\194\160', ' ')))
  if starts(s, '>') then
    s = s:sub(2)
  elseif starts(s, '❯') then
    s = s:sub(#'❯' + 1)
  end
  s = vim.trim(s)
  -- A fresh session may show a dimmed suggestion ('Try "…"'), which is not
  -- input. strip_ansi removes the dimming, so match its shape.
  if s:match('^Try ".*"$') then
    return ''
  end
  return s
end

local function same_line(a, b)
  return vim.trim((a:gsub('\194\160', ' '))) == vim.trim((b:gsub('\194\160', ' ')))
end

--- Feature 018 (research R8, contracts/judge.md, Adapter): the input box
--- at the bottom of the screen: 'empty' (no typed text), 'text' (typed,
--- not sent) or 'unknown' (no prompt line or box found, a numbered menu in
--- place of the input, or content that cannot be told from a suggestion).
--- `ansi` (optional, dogfooding D1) is the same screen with its colour
--- codes: content left after dropping dimmed text is typed text. Without
--- it, content in the box is 'unknown': Claude Code's dimmed suggested
--- prompt looks like typed text once the colours are stripped. Pure.
function M.input_box(screen, ansi)
  if type(screen) ~= 'table' then
    return 'unknown'
  end
  local bottom = #screen
  while bottom > 0 and vim.trim(screen[bottom]) == '' do
    bottom = bottom - 1
  end
  local prompt
  for i = bottom, math.max(1, bottom - M.BOTTOM + 1), -1 do
    if is_prompt(screen[i]) then
      prompt = i
      break
    end
  end
  if not prompt then
    return 'unknown'
  end
  local top
  for i = prompt - 1, math.max(1, prompt - 3), -1 do
    if is_box_line(screen[i]) then
      top = i
      break
    end
  end
  if not top then
    return 'unknown'
  end
  for i = top, bottom do
    if option(screen[i]) then
      return 'unknown'
    end
  end
  if prompt_content(screen[prompt]) == '' then
    return 'empty'
  end
  if type(ansi) ~= 'table' then
    return 'unknown'
  end
  for i = #ansi, 1, -1 do
    local raw = type(ansi[i]) == 'string' and ansi[i] or ''
    if same_line(sgr_text(raw, false), screen[prompt]) then
      return prompt_content(sgr_text(raw, true)) == '' and 'empty' or 'text'
    end
  end
  return 'unknown'
end

--- Feature 008: true only when the input box is at the bottom with an empty
--- prompt line, and no numbered menu is shown in or below it. Pure. Built
--- on input_box since Feature 018, with the same results.
function M.start_ready(screen)
  return type(screen) == 'table' and not M.read(screen).understood and M.input_box(screen) == 'empty'
end

-- R4: confirm the two-step delivery in dogfooding (T046)
function M.deliver_reply(_, text)
  return { { text = text }, { keys = { 'Enter' } } }
end

return M
