-- Headless acceptance runner for Feature 019 (Readable UI and In-App Help).
--   nvim --headless --clean -l tests/readable.lua
-- Cases U1–U20 of specs/019-readable-ui-and-help/quickstart.md: separators
-- and parts, the question band, key hints, wrapped judge lines, Herdr names
-- (tabs), colours and presets, the help page, the audit and rules styling,
-- and the judge shared between two Neovims (U17–U20, the second one being
-- tests/fixtures/judge_holder.lua run with vim.system).
-- Isolated: HOME and every XDG_* folder point at a temporary folder, Herdr is
-- the scripted fake server of tests/support.lua, the judge is
-- tests/fixtures/fake_judge.lua. The real Herdr, real model providers and the
-- maintainer's state are never reached. SPECFORGE_RUNS=n repeats U17–U20
-- (default 1; the verification ran 10). Exits nonzero on any failure.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfu-XXXXXX')))
vim.env.HOME = TMP .. '/home'
vim.fn.mkdir(vim.env.HOME, 'p')
vim.env.HERDR_SOCKET_PATH = TMP .. '/herdr.sock'
vim.env.HERDR_PANE_ID = nil
vim.env.XDG_STATE_HOME = TMP .. '/state'
vim.env.XDG_CONFIG_HOME = TMP .. '/config'
vim.env.XDG_DATA_HOME = TMP .. '/data'
vim.env.XDG_CACHE_HOME = TMP .. '/cache'
vim.opt.runtimepath:prepend(ROOT)
package.path = ROOT .. '/?.lua;' .. package.path
vim.g.specforge = { watch = false }
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.termguicolors = true

local T = dofile(ROOT .. '/tests/support.lua')
local herdr = require('specforge.herdr')
local dashboard = require('specforge.dashboard')
local inbox = require('specforge.inbox')
local audit = require('specforge.audit')
local policy = require('specforge.policy')
local rules = require('specforge.rules')
local usage = require('specforge.usage')
local ui = require('specforge.ui')
local FJ = require('tests.fixtures.fake_judge')
local S = T.S
local check, eq, wait_until = T.check, T.eq, T.wait_until
local fake_herdr, make_checkout, register, write = T.fake_herdr, T.make_checkout, T.register, T.write
local pane, snapshot, press = T.pane, T.snapshot, T.press

vim.notify = function() end
vim.ui.input = function(_, cb)
  vim.schedule(function()
    cb(nil)
  end)
end
-- Confirmations take their first choice (U19's send), other dialogs none.
vim.ui.select = function(items, _, cb)
  vim.schedule(function()
    cb(items[1])
  end)
end

---------------------------------------------------------------------------
-- Fixture
---------------------------------------------------------------------------

local FAKE = 'tests.fixtures.fake_judge'
local PROJ, PROJ2, PROJ3, WT, WT2, OUTSIDE
local F

local function make_proj(name)
  local dir = make_checkout(name, { features = { '001-done', '002-progress', '003-notasks' } })
  for _, f in ipairs({ '001-done', '002-progress', '003-notasks' }) do
    write(dir .. '/specs/' .. f .. '/plan.md', '# Plan\n')
  end
  write(dir .. '/specs/001-done/tasks.md', '# Tasks\n\n- [x] T001 One\n')
  write(dir .. '/specs/002-progress/tasks.md', '# Tasks\n\n- [x] T001 One\n- [ ] T002 Add the counter\n')
  return dir
end

local WORK = '✻ Working… (3s · esc to interrupt)\n'
local BOX = { '╭──────────────────────────────────╮', '│ >                                │',
  '╰──────────────────────────────────╯', '  ? for shortcuts' }

--- A Claude Code screen: `above` (agent output), then the message (its first
--- line after ⏺, the others indented), then the input box.
local function claude_screen(message, above)
  local out = vim.deepcopy(above or { 'build output', 'more output', '' })
  for i, l in ipairs(message) do
    out[#out + 1] = (i == 1 and '⏺ ' or '  ') .. l
  end
  out[#out + 1] = ''
  vim.list_extend(out, BOX)
  return table.concat(out, '\n')
end

-- A 003-like clarify turn: a heading, an options table, a recommendation
-- and an instruction line.
local CLARIFY = {
  '## Question 1: Where do the summaries live?',
  '',
  '| Option | Answer                     |',
  '|--------|----------------------------|',
  '| A      | One SQLite file per project |',
  '| B      | Plain JSON files           |',
  '',
  '**Recommended:** Option A — one file, easy to back up.',
  '',
  'Reply with the option letter, or say "yes" to accept. Which option do you pick?',
}
-- U12: agent output that looks like SpecForge's own layout.
local LOOKALIKE = { '──── X ────', '[t] reply', '▌ not a band', '' }

local function screen(question, tag)
  return 'build output ' .. (tag or '') .. '\nmore output\n\n' .. question .. '\n> '
end

local function judge_cfg()
  return { watch = false, inbox = { confirm_ms = 2000 }, judge = { projects = {
    [PROJ] = { mode = 'show', judge = FAKE }, [PROJ2] = { mode = 'auto', judge = FAKE },
    [PROJ3] = { mode = 'show', judge = FAKE } } } }
end

-- Panes: w1 is the workspace of proj's 002-progress with two tabs: tab 1
-- holds the codex agent w1:p2 and a shell w1:p3, tab 2 ("stats impl")
-- the claude agent w1:p1. w2 (proj 001), w3 (proj2 002), w4 outside,
-- w5 a blocked claude on proj 003, w9 the second Neovim's pane ("bibref").
local function snap()
  local p1 = pane('w1:p1', 'w1', { agent = 'claude', status = 'working', cwd = PROJ, token = '002-progress' })
  p1.tab_id = 'w1:t2'
  local panes = {
    p1,
    pane('w1:p2', 'w1', { agent = 'codex', status = 'idle', cwd = PROJ, token = '002-progress' }),
    pane('w1:p3', 'w1', { cwd = PROJ }),
    pane('w2:p1', 'w2', { agent = 'codex', cwd = PROJ, token = '001-done' }),
    pane('w3:p1', 'w3', { agent = 'codex', cwd = PROJ2, token = '002-progress' }),
    pane('w4:p1', 'w4', { agent = 'codex', cwd = OUTSIDE }),
    pane('w5:p1', 'w5', { agent = 'claude', cwd = PROJ, token = '003-notasks' }),
    pane('w9:p1', 'w9', { cwd = PROJ }),
    pane('w6:p1', 'w6', { agent = 'codex', cwd = PROJ3, token = '002-progress' }),
  }
  local s = snapshot(panes, {
    { workspace_id = 'w1', label = '002-progress', tokens = { specforge_feature = '002-progress' },
      worktree = { checkout_path = WT2 } },
    { workspace_id = 'w9', label = 'bibref', tokens = vim.empty_dict() },
  })
  s.tabs = {
    { tab_id = 'w1:t1', workspace_id = 'w1', number = 1, label = '1', focused = false, pane_count = 2 },
    { tab_id = 'w1:t2', workspace_id = 'w1', number = 2, label = 'stats impl', focused = false, pane_count = 1 },
    { tab_id = 'w9:t1', workspace_id = 'w9', number = 1, label = '1', focused = false, pane_count = 1 },
  }
  for _, a in ipairs(s.agents) do
    a.state_change_seq = 1
    a.completion_seq = vim.NIL
  end
  return s
end

local teardown -- forward

--- opts.before_open(): runs once the fake Herdr listens, before this
--- Neovim's dashboard opens (U17–U20 start the second Neovim there, so it
--- holds the judge lock first).
local function setup(opts)
  opts = opts or {}
  teardown() -- a failed case leaves its views open (and its second Neovim)
  FJ.reset()
  policy._reset()
  PROJ, PROJ2, PROJ3 = make_proj('proj'), make_proj('proj2'), make_proj('proj3') -- proj3: U18b registers it
  WT = T.make_worktree(PROJ, '.claude/worktrees/wt', '003-notasks') -- unregistered (dimmed)
  WT2 = T.make_worktree(PROJ, '.claude/worktrees/w2', '002-progress') -- 002's workspace
  OUTSIDE = TMP .. '/outside-' .. tostring(uv.hrtime())
  vim.fn.mkdir(OUTSIDE, 'p')
  OUTSIDE = uv.fs_realpath(OUTSIDE)
  vim.g.specforge = judge_cfg()
  register(PROJ)
  register(PROJ2)
  register(WT2)
  local screens = {}
  for _, id in ipairs({ 'w1:p1', 'w1:p2', 'w2:p1', 'w3:p1', 'w4:p1', 'w5:p1', 'w6:p1' }) do
    screens[id] = { visible = WORK }
  end
  F = fake_herdr({ snapshot = snap(), screens = screens })
  F.start()
  if opts.before_open then
    opts.before_open()
  end
  T.open_dashboard()
  wait_until(function()
    return herdr.status() == 'live' and S.agents ~= nil
  end, 4000, 'dashboard live')
end

local FILLERS = {}

local stop_child -- forward

teardown = function()
  if stop_child then
    stop_child(9)
  end
  for _, w in ipairs(FILLERS) do
    if vim.api.nvim_win_is_valid(w) then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
  FILLERS = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= '' then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
  inbox.close_view()
  audit.close_view()
  rules.close_view()
  usage.close_view()
  dashboard.close()
  pcall(require('specforge.judgelock').release)
  if F then
    F.stop()
    F = nil
  end
end

local function waiting(id)
  local it = inbox.item_for(id)
  return it and it.type == 'waiting' and it or nil
end

local function finish_screen(id, text)
  F.finish(id, 'idle', text)
  local want = F.agent_of(id).completion_seq
  wait_until(function()
    local it = waiting(id)
    return it and it.completion == want
  end, 4000, 'waiting item of ' .. id)
  return waiting(id)
end

local function decided(id)
  wait_until(function()
    local it = waiting(id)
    return it and type(it.decision) == 'table' and not it.rejudging
  end, 4000, 'judge decision for ' .. id)
  return waiting(id).decision
end

local function records(filter)
  local out = {}
  local dir = vim.fn.stdpath('state') .. '/specforge/audit'
  if not uv.fs_stat(dir) then
    return out
  end
  for name in vim.fs.dir(dir) do
    for line in io.lines(dir .. '/' .. name) do
      local r = vim.json.decode(line)
      local keep = true
      for k, v in pairs(filter or {}) do
        keep = keep and r[k] == v
      end
      if keep then
        out[#out + 1] = r
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Reading a rendered buffer
---------------------------------------------------------------------------

--- Lines and the SpecForge extmarks of `buf`, one table per mark.
local function read_buf(buf)
  local ls = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local out = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ui.NS, 0, -1, { details = true })) do
    local d = m[4]
    local vt = d.virt_text and d.virt_text[1]
    out[#out + 1] = {
      row = m[2] + 1, col = m[3], end_col = d.end_col, group = d.hl_group, line = d.line_hl_group,
      virt = vt and vt[1], virt_group = vt and vt[2],
      text = d.end_col and d.end_row == m[2] and (ls[m[2] + 1] or ''):sub(m[3] + 1, d.end_col) or nil,
    }
  end
  return ls, out
end

local function marks_on(ms, row)
  return vim.tbl_filter(function(m)
    return m.row == row
  end, ms)
end

local function groups_on(ms, row)
  local g = {}
  for _, m in ipairs(marks_on(ms, row)) do
    g[m.group or m.line or m.virt_group or '?'] = true
  end
  return g
end

--- Separator rows: { row, title }; with `ms`, only rows marked as a rule
--- (the help page shows a separator as a sample in Colours).
local function separators(ls, ms)
  local out = {}
  for i, l in ipairs(ls) do
    if l:find('^────') and (not ms or vim.iter(ms):any(function(m)
      return m.row == i and m.group == ui.RULE
    end)) then
      out[#out + 1] = { row = i, title = vim.trim((l:match('^──── (.-) ─') or l:match('^──── (.-)$') or '')) }
    end
  end
  return out
end

--- U1/U3: one empty line around each separator, its title and rule marked,
--- its width the window's less one.
local function check_separators(ls, ms, width, what)
  for _, s in ipairs(separators(ls, ms)) do
    if s.row > 1 then
      eq(ls[s.row - 1], '', what .. ': empty line above ' .. s.title)
    end
    eq(ls[s.row + 1], '', what .. ': empty line below ' .. s.title)
    check(vim.fn.strdisplaywidth(ls[s.row]) <= width - 1, what .. ': separator fits ' .. width .. ': ' .. ls[s.row])
    local g = groups_on(ms, s.row)
    check(g[ui.RULE], what .. ': rule marked on ' .. ls[s.row])
    if s.title ~= '' then
      check(g[ui.SECTION], what .. ': title marked on ' .. ls[s.row])
    end
  end
end

local function titles(ls, ms)
  return vim.tbl_map(function(s)
    return s.title
  end, separators(ls, ms))
end

-- Headless Neovim has no UI: the screen stays 80 columns wide, so the
-- widest case is 80 (not 120) and narrower windows get a filler window
-- beside them.
local function set_width(buf, w)
  local win = vim.fn.bufwinid(buf)
  if w < vim.o.columns and #FILLERS == 0 then
    local cur = vim.api.nvim_get_current_win()
    vim.api.nvim_set_current_win(win)
    vim.cmd('rightbelow vnew')
    FILLERS[#FILLERS + 1] = vim.api.nvim_get_current_win()
    vim.api.nvim_set_current_win(cur)
  end
  vim.api.nvim_win_set_width(win, w)
  return vim.api.nvim_win_get_width(win)
end

local WIDTHS = { 80, 60, 40 }

local function open_inbox(id)
  inbox.open_view(id)
  inbox._view.sel = id
  inbox._render_view()
  return read_buf(inbox._view.buf)
end

--- The rows of a part: from its separator to the next one.
local function part(ls, title)
  local from
  for i, l in ipairs(ls) do
    if from and l:find('^────') then
      return from, i - 1
    end
    if l:find('^──── ' .. vim.pesc(title)) then
      from = i
    end
  end
  return from, from and #ls or nil
end

local function flat(s)
  return (s:gsub('%s+', ' '))
end

local CASES = {}
local function case(name, fn)
  CASES[#CASES + 1] = { name, fn }
end

---------------------------------------------------------------------------
-- US1: parts, separators and the question band (U1–U5, U8, U12)
---------------------------------------------------------------------------

case('U1: the dashboard has Inbox, Projects and Messages parts under separators at every width', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY))
  dashboard._message('a message')
  for _, w in ipairs(WIDTHS) do
    do
      set_width(S.buf, w)
      dashboard._render()
      local ls, ms = read_buf(S.buf)
      local t = titles(ls)
      eq(#t, 3, 'three parts at ' .. w .. ':\n' .. table.concat(ls, '\n'))
      check(t[1]:find('^Inbox %(1%)') or ('Inbox (1)'):find(t[1], 1, true) == 1, 'Inbox first: ' .. t[1])
      check(('Projects'):find(t[2], 1, true) == 1 or t[2] == 'Projects', 'Projects second: ' .. t[2])
      check(('Messages'):find(t[3], 1, true) == 1 or t[3] == 'Messages', 'Messages third: ' .. t[3])
      check_separators(ls, ms, w, 'dashboard ' .. w)
    end
  end
  teardown()
end)

case('U2: the inbox has Question, Judge and Agent output parts; a blocked prompt has Blocked', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY, LOOKALIKE))
  decided('w1:p1')
  for _, w in ipairs(WIDTHS) do
    do
      open_inbox('w1:p1')
      set_width(inbox._view.buf, w)
      local ls, ms = open_inbox('w1:p1')
      local t = titles(ls)
      local want = { 'Question', 'Judge', 'Agent output (not stored)' }
      local got = {}
      for _, x in ipairs(t) do
        for _, y in ipairs(want) do
          if y:find(x, 1, true) == 1 and #x > 3 then
            got[#got + 1] = y
          end
        end
      end
      eq(got, want, 'parts at ' .. w .. ':\n' .. table.concat(ls, '\n'))
      check_separators(ls, ms, w, 'inbox ' .. w)
      local j1, j2 = part(ls, 'Judge')
      local keys = 0
      for i = j1, j2 do
        keys = keys + (ls[i]:find('^%[t%] reply') and 1 or 0)
      end
      eq(keys, 1, 'one key line after the judge block')
    end
  end
  -- A blocked 006 prompt.
  F.screens['w5:p1'] = { visible = 'Edit file src/a.lua\nDo you want to proceed?\n❯ 1. Yes\n  2. No\n' }
  F.finish('w5:p1', 'blocked')
  local ls, ms
  wait_until(function()
    local it = inbox.item_for('w5:p1')
    if not (it and it.type ~= 'waiting') then
      return false
    end
    ls, ms = open_inbox('w5:p1')
    return table.concat(ls, '\n'):find('Agent output', 1, true) and not table.concat(ls, '\n'):find('(reading…)', 1, true)
  end, 4000, 'blocked item read')
  local t = table.concat(titles(ls, ms), '|')
  check(t:find('Blocked', 1, true) and t:find('Agent output', 1, true), 'blocked parts: ' .. t)
  check_separators(ls, ms, 40, 'blocked')
  -- D5: the blocked item's question line wraps at 40 columns, never cut.
  local flat = table.concat(ls, '\n'):gsub('\n%s*', ' ')
  check(flat:find('Question (reported by the agent, adapter: claude)', 1, true), table.concat(ls, '\n'))
  teardown()
end)

case('U3: audit, rules, usage and help have their separators', function()
  setup()
  local it = finish_screen('w1:p1', claude_screen(CLARIFY))
  decided('w1:p1')
  local _ = it
  audit.open_view({})
  local ls, ms = read_buf(audit._view.buf)
  check(#separators(ls) >= 1, 'audit grouped by project:\n' .. table.concat(ls, '\n'))
  check_separators(ls, ms, vim.api.nvim_win_get_width(0), 'audit')
  audit.close_view()
  rules.open_view()
  ls, ms = read_buf(rules._view.buf)
  local t = titles(ls)
  eq(t[1], 'Built-in', 'rules: Built-in first')
  eq(t[2], 'All projects', 'rules: All projects')
  check_separators(ls, ms, vim.api.nvim_win_get_width(0), 'rules')
  rules.close_view()
  usage.open()
  ls, ms = read_buf(usage._view.buf)
  check_separators(ls, ms, vim.api.nvim_win_get_width(0), 'usage')
  usage.close_view()
  local hl, hm, rows = ui.help(84)
  local hs = {}
  for _, r in ipairs(rows) do
    hs[#hs + 1] = vim.trim(hl[r]:match('^──── (.-) ─'))
  end
  eq(hs, { 'Quick start', 'Keys', 'Colours', 'Words' }, 'help parts')
  local bufm = {}
  for _, m in ipairs(hm) do
    bufm[#bufm + 1] = { row = m.line + 1, group = m.group }
  end
  eq(hl[1] == '' and 'blank' or 'text', 'text', 'nothing empty above the first line of the help')
  teardown()
end)

case('U4: a separator cuts its title at a word, then shows the rule alone', function()
  local title = 'Agent output (not stored) of a very long title'
  local s40 = ui.separator(title, 40)
  check(s40:find('^──── Agent output %(not stored%) of a very long title') == nil, 'too long for 40 anyway')
  local s = ui.separator('Agent output (not stored)', 40)
  check(s:find('^──── Agent output %(not stored%) ─'), '40: whole title: ' .. s)
  eq(vim.fn.strdisplaywidth(s), 39, '40: fills width-1')
  s = ui.separator('Agent output (not stored)', 14)
  check(s:find('…', 1, true) and s:find('^──── Agent'), '14: cut at a word with …: ' .. s)
  check(vim.fn.strdisplaywidth(s) <= 13, '14: fits')
  s = ui.separator('Agent output (not stored)', 10)
  check(not s:find('%a'), '10: the rule alone: ' .. s)
  -- ui.wrap (T008): nothing lost, every line fits.
  local text = vim.trim(string.rep('wrapping keeps every word of a long judge reason whole ', 6)):sub(1, 300)
  local wrapped = ui.wrap(text, 40, '│ ', '│   ')
  local words = {}
  for _, l in ipairs(wrapped) do
    check(vim.fn.strdisplaywidth(l) <= 40, 'wrapped line fits 40: ' .. l)
    words[#words + 1] = (l:gsub('^│ +', ''))
  end
  eq(flat(table.concat(words, ' ')), flat(text), 'the joined words are equal')
  -- ui.keys (T008): no hint split across lines.
  local list = {}
  for _, k in ipairs({ 'j/k', 'Enter', 'n', 'w', 'A', 'X', 'f', 'i', 'L' }) do
    list[#list + 1] = { k, ({ 'move', 'open', 'new_feature', 'workspace', 'agent', 'close_ws', 'pane', 'inbox',
      'audit' })[#list + 1] }
  end
  local kl = ui.keys(list, 40)
  local all = table.concat(kl, '\n')
  for _, kw in ipairs(list) do
    check(all:find('[' .. kw[1] .. '] ' .. ui.ACTIONS[kw[2]], 1, true), 'hint whole on one line: ' .. kw[1])
  end
  for _, l in ipairs(kl) do
    check(vim.fn.strdisplaywidth(l) <= 40, 'key line fits 40: ' .. l)
  end
end)

case('U5: the whole last message is the band; a long one shows its last 40 lines', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY))
  local ls, ms = open_inbox('w1:p1')
  for _, l in ipairs(CLARIFY) do
    if l ~= '' then
      local row
      for i, x in ipairs(ls) do
        if x:find(vim.trim(l:sub(1, 30)), 1, true) and not x:find('^────') then
          row = row or i
        end
      end
      check(row, 'message line shown: ' .. l .. '\n' .. table.concat(ls, '\n'))
      local g = groups_on(ms, row)
      check(g[ui.QUESTION_BAR] or g['SpecForgeQuestionBar'] or vim.iter(marks_on(ms, row)):any(function(m)
        return m.virt == '▌'
      end), 'band bar on ' .. ls[row])
      check(vim.iter(marks_on(ms, row)):any(function(m)
        return m.line == 'SpecForgeQuestion'
      end), 'band line highlight on ' .. ls[row])
      check(not g.SpecForgeAgentText, 'not agent text: ' .. ls[row])
    end
  end
  wait_until(function()
    ls, ms = open_inbox('w1:p1')
    return not table.concat(ls, '\n'):find('(reading…)', 1, true)
  end, 4000, 'context read')
  local a1, a2 = part(ls, 'Agent output')
  local out = table.concat(vim.list_slice(ls, a1, a2), '\n')
  check(out:find('more output', 1, true), 'lines before the message are agent output\n' .. out)
  check(not out:find('Option A', 1, true), 'the message is not repeated as agent output\n' .. out)
  -- 50 lines.
  local long = {}
  for i = 1, 49 do
    long[i] = 'line ' .. i
  end
  long[50] = 'Shall I go on?'
  F.work('w1:p1')
  finish_screen('w1:p1', claude_screen(long))
  ls, ms = open_inbox('w1:p1')
  local banded = 0
  for _, m in ipairs(ms) do
    banded = banded + (m.line == 'SpecForgeQuestion' and 1 or 0)
  end
  eq(banded, 40, 'the last 40 lines banded')
  check(table.concat(ls, '\n'):find('… 10 earlier lines of this message are under Agent output', 1, true),
    'one line says how many are above\n' .. table.concat(ls, '\n'))
  teardown()
end)

case('U8b: a redraw keeps where the reader scrolled to; j/k place the cursor on the item', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY, LOOKALIKE))
  open_inbox('w1:p1')
  local win = vim.fn.bufwinid(inbox._view.buf)
  local n = vim.api.nvim_buf_line_count(inbox._view.buf)
  local item = vim.api.nvim_win_get_cursor(win)[1]
  vim.api.nvim_win_set_cursor(win, { n, 0 })
  inbox._render_view()
  eq(vim.api.nvim_win_get_cursor(win)[1], n, 'cursor stays after a redraw')
  inbox.move(1)
  eq(vim.api.nvim_win_get_cursor(win)[1], item, 'j goes back to the item')
  teardown()
end)

case('U8: resizing the inbox window renders it again at the new width', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY))
  open_inbox('w1:p1')
  local before = uv.hrtime()
  set_width(inbox._view.buf, 50)
  -- Headless Neovim does not redraw, so it fires no WinResized itself.
  vim.api.nvim_exec_autocmds('WinResized', {})
  local ok = vim.wait(300, function()
    local ls = vim.api.nvim_buf_get_lines(inbox._view.buf, 0, -1, false)
    local s = separators(ls)[1]
    return s and vim.fn.strdisplaywidth(ls[s.row]) == 49
  end, 5)
  local ms_taken = (uv.hrtime() - before) / 1e6
  check(ok, 'rendered again at 50')
  check(ms_taken < 150, 'within about 100 ms: ' .. ms_taken)
  local ls, marks = read_buf(inbox._view.buf)
  check_separators(ls, marks, 50, 'resized')
  teardown()
end)

case('U12: agent text that looks like a separator, a key or a band gets no such mark', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY, LOOKALIKE))
  local ls, ms
  wait_until(function()
    ls, ms = open_inbox('w1:p1')
    return table.concat(ls, '\n'):find('[t] reply', 1, true) ~= nil and not table.concat(ls, '\n'):find('(reading…)', 1, true)
  end, 4000, 'context read')
  local a1, a2 = part(ls, 'Agent output')
  check(a1, 'agent output part')
  for i = a1 + 1, a2 do
    local l = ls[i]
    if l:find('──── X', 1, true) or l:find('[t] reply', 1, true) or l:find('▌ not a band', 1, true) then
      local g = groups_on(ms, i)
      for _, bad in ipairs({ ui.SECTION, ui.RULE, ui.KEY, ui.KEY_ACTION, 'SpecForgeQuestion' }) do
        check(not g[bad], 'no ' .. bad .. ' on agent text: ' .. l)
      end
      check(not vim.iter(marks_on(ms, i)):any(function(m)
        return m.virt ~= nil
      end), 'no bar on agent text: ' .. l)
    end
  end
  teardown()
end)

---------------------------------------------------------------------------
-- US2/US3: keys, help, judge lines, names, colours (U6, U7, U9–U11, U13–U16)
---------------------------------------------------------------------------

--- Every `[x] word` hint of `ls` is a known action, marked Key and KeyAction.
local function check_hints(ls, ms, what)
  local words = {}
  for _, w in pairs(ui.ACTIONS) do
    words[w] = true
  end
  for i, l in ipairs(ls) do
    check(not l:find('Keys:', 1, true), what .. ': no "Keys:" ' .. l)
    -- Review 1 B4: no old "press x" hint in SpecForge's own lines.
    local g0 = groups_on(ms, i)
    if not g0[ui.AGENT_TEXT] and not g0[ui.QUESTION] then
      check(not l:lower():find('press %S'), what .. ': no "press x": ' .. l)
    end
    -- A hint at the end of a sentence is marked too.
    if not l:find('^%s*%[') and #ui.trailing_key_marks(l) > 0 then
      check(g0[ui.KEY] and g0[ui.KEY_ACTION], what .. ': hint in a sentence marked: ' .. l)
    end
    if l:find('^%s*%[[^%]]+%] %S') then
      for key, word in l:gmatch('%[([^%]]+)%] ([^%[]-)%s*%f[%[%z]') do
        word = vim.trim(word)
        if word ~= '' and not words[word] then
          -- a hint on a dashboard row ends at its own text
          word = word:match('^(.-)%s%s') or word
        end
        check(words[vim.trim(word)], what .. ': action word "' .. word .. '" of [' .. key .. '] is ui.ACTIONS: ' .. l)
      end
      local g = groups_on(ms, i)
      check(g[ui.KEY] and g[ui.KEY_ACTION], what .. ': key and action marked: ' .. l)
    end
  end
end

case('U6: every view writes its keys as [key] word with known words, marked', function()
  setup()
  finish_screen('w1:p1', claude_screen(CLARIFY))
  decided('w1:p1')
  -- Review 1 B4: a dimmed row's message and the empty vocabulary.
  local row
  wait_until(function()
    T.expand_all()
    for lnum, r in pairs(S.rows) do
      if r.kind == 'unregistered' then
        row = lnum
      end
    end
    return row
  end, 4000, 'a dimmed row\n' .. T.text())
  check(row, 'a dimmed row\n' .. T.text())
  vim.api.nvim_win_set_cursor(vim.fn.bufwinid(S.buf), { row, 0 })
  vim.api.nvim_feedkeys('w', 'x', false)
  dashboard._render()
  check(T.has('is not registered · [a] add  [D] register all'), 'dimmed-row message\n' .. T.text())
  local ls, ms = read_buf(S.buf)
  check_hints(ls, ms, 'dashboard')
  local vocabulary = require('specforge.vocabulary')
  vocabulary.open()
  ls, ms = read_buf(vocabulary._state.buf)
  check_hints(ls, ms, 'vocabulary')
  check(table.concat(ls, '\n'):find('[K] explain', 1, true), 'vocabulary empty state\n' .. table.concat(ls, '\n'))
  pcall(vocabulary.close)
  ls, ms = open_inbox('w1:p1')
  check_hints(ls, ms, 'inbox')
  inbox.close_view()
  audit.open_view({})
  ls, ms = read_buf(audit._view.buf)
  check_hints(ls, ms, 'audit')
  audit.close_view()
  rules.open_view()
  ls, ms = read_buf(rules._view.buf)
  check_hints(ls, ms, 'rules')
  rules.close_view()
  usage.open()
  ls, ms = read_buf(usage._view.buf)
  check_hints(ls, ms, 'usage')
  usage.close_view()
  eq(require('specforge.reader').KEY_HINT:find('%[K%] explain') ~= nil, true, 'reader hint')
  teardown()
end)

case('U7: a long reason, kind and facts wrap whole with a hanging indent and the judge bar', function()
  setup()
  local reason = string.rep('the agent asks which storage to use and the plan does not say ', 5)
  reason = vim.trim(reason):sub(1, 300)
  local kind = 'asks which of several storage options to choose for the summaries of a project'
  FJ.script = { { match = 'U7', result = { waiting = true, question = 'Which option do you pick?',
    reason = reason, kind = kind } } }
  finish_screen('w2:p1', screen('Which option do you pick?', 'U7'))
  decided('w2:p1')
  for _, w in ipairs({ 60, 40 }) do
    do
      open_inbox('w2:p1')
      set_width(inbox._view.buf, w)
      local ls, ms = open_inbox('w2:p1')
      local j1, j2 = part(ls, 'Judge')
      check(j1, 'judge part at ' .. w)
      local body = {}
      for i = j1 + 2, j2 do
        local l = ls[i]
        if l:find('^%[t%]') or l == '' then
          break
        end
        body[#body + 1] = l
        local own_end = vim.endswith(waiting('w2:p1').decision.reason, '…')
          and vim.endswith(l, (waiting('w2:p1').decision.reason:match('(%S+)$')))
        check(own_end or not l:find('…$'), 'no judge line cut at ' .. w .. ': ' .. l .. '\n' .. table.concat(ls, '\n'))
        check(vim.iter(marks_on(ms, i)):any(function(m)
          return m.virt == '│' and m.virt_group == ui.JUDGE
        end), 'judge bar on ' .. l)
      end
      local text = flat(table.concat(body, ' '))
      -- The judge contract stores at most policy.MAX_REASON characters;
      -- what is stored is shown whole.
      local stored = waiting('w2:p1').decision.reason
      check(#stored >= policy.MAX_REASON - 3, 'a long reason stored')
      check(text:find(flat(stored), 1, true), 'whole reason at ' .. w .. ':\n' .. table.concat(body, '\n'))
      check(text:find(kind, 1, true), 'whole kind at ' .. w)
      for k = 2, #body do
        check(body[k]:find('^ ') ~= nil, 'continuation indented: ' .. body[k])
      end
    end
  end
  teardown()
end)

case('U9: rows name the workspace and the tab (number and label, panes), never Herdr IDs', function()
  setup()
  T.expand_all()
  wait_until(function()
    T.expand_all()
    return T.has('claude · tab 2 "stats impl"') and not T.has('not yet observed')
  end, 6000, 'agent rows\n' .. T.text())
  local t = T.text()
  check(t:find('workspace "002-progress" · ', 1, true), 'workspace row\n' .. t)
  check(t:find('claude · tab 2 "stats impl" · working  [by tag]', 1, true), 'renamed tab\n' .. t)
  check(t:find('codex · tab 1 · 2 panes · idle', 1, true), 'split tab\n' .. t)
  -- Review 1 B3: the fixture's real IDs (workspaces w1…, panes w1:p1…).
  -- (A worktree folder of the fixture is itself named w2: its paths are left out.)
  local bare = t:gsub('/%S+', ''):gsub('[▾▸] w%d+  ', '')
  check(not bare:find('w%d+:p%d+') and not bare:find('[%s"(]w%d+[%s":)]') and not bare:find('(pane ', 1, true)
    and not bare:find('Workspace ', 1, true), 'no IDs\n' .. t)
  check(t:find('/w2  workspace "002-progress" · agents', 1, true), 'worktree row names the label\n' .. t)
  local ls, ms = read_buf(S.buf)
  for i, l in ipairs(ls) do
    if l:find('stats impl', 1, true) then
      local g = groups_on(ms, i)
      check(g[ui.PANE] and g[ui.TAB], 'agent row marked: ' .. l)
    elseif l:find('workspace "002-progress"', 1, true) then
      check(groups_on(ms, i)[ui.WORKSPACE], 'workspace row marked: ' .. l)
    end
  end
  teardown()
end)

case('U10: the 016–018 lines carry their groups', function()
  setup()
  T.expand_all()
  wait_until(function()
    T.expand_all()
    return T.has('not registered ·')
  end, 6000, 'dimmed worktree\n' .. T.text())
  local ls, ms = read_buf(S.buf)
  local wt
  for i, l in ipairs(ls) do
    if l:find('not registered ·', 1, true) then
      wt = i
    end
  end
  check(wt, 'dimmed worktree row\n' .. table.concat(ls, '\n'))
  check(groups_on(ms, wt).SpecForgeUnregistered, 'worktree row in SpecForgeUnregistered')
  -- The unknown-project item and task facts.
  finish_screen('w4:p1', screen('Shall I go on?', 'U10'))
  ls, ms = open_inbox('w4:p1')
  for i, l in ipairs(ls) do
    if l:find('judge: off (project unknown)', 1, true) then
      check(groups_on(ms, i)[ui.JUDGE], 'unknown project in SpecForgeJudge')
    end
  end
  FJ.script = { { match = 'U10b', result = { waiting = true, question = 'Shall I continue?', rule = 'S1',
    reason = 'fits S1' } } }
  finish_screen('w1:p2', screen('Shall I continue?', 'U10b'))
  decided('w1:p2')
  ls, ms = open_inbox('w1:p2')
  local facts, builtin
  for i, l in ipairs(ls) do
    if l:find('facts:', 1, true) then
      facts = groups_on(ms, i)[ui.JUDGE_LABEL]
    end
    if l:find('S1 built-in', 1, true) then
      builtin = groups_on(ms, i)[ui.BUILTIN]
    end
  end
  check(facts, 'facts label in SpecForgeJudgeLabel\n' .. table.concat(ls, '\n'))
  check(builtin, 'S1 built-in in SpecForgeBuiltin')
  teardown()
end)

case('U11: hand-set groups survive; colorscheme preset links; no termguicolors falls back to links', function()
  vim.g.specforge = { watch = false }
  ui.setup()
  vim.api.nvim_set_hl(0, 'SpecForgeTab', { fg = '#123456' })
  vim.api.nvim_set_hl(0, 'SpecForgeKey', { fg = '#654321', bold = true })
  vim.api.nvim_exec_autocmds('ColorScheme', {})
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeTab' }).fg, 0x123456, 'hand-set Tab kept')
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeKey' }).fg, 0x654321, 'hand-set Key kept')
  local function visible(name)
    local h = vim.api.nvim_get_hl(0, { name = name })
    return h.link or h.fg or h.bg or h.reverse or h.underline
  end
  for _, s in ipairs(ui.NEW_STYLES) do
    check(visible(s.name), 'herdr preset: visible ' .. s.name)
  end
  vim.g.specforge = { watch = false, ui = { preset = 'colorscheme' } }
  vim.api.nvim_exec_autocmds('ColorScheme', {})
  for _, s in ipairs(ui.NEW_STYLES) do
    if s.name ~= 'SpecForgeTab' and s.name ~= 'SpecForgeKey' then
      local h = vim.api.nvim_get_hl(0, { name = s.name })
      check(h.link or type(s.link) == 'function', 'colorscheme preset links ' .. s.name)
      check(visible(s.name), 'colorscheme preset: visible ' .. s.name)
    end
  end
  vim.g.specforge = { watch = false }
  vim.o.termguicolors = false
  vim.api.nvim_exec_autocmds('ColorScheme', {})
  for _, s in ipairs(ui.NEW_STYLES) do
    if s.name ~= 'SpecForgeTab' and s.name ~= 'SpecForgeKey' then
      check(visible(s.name), 'notermguicolors: visible ' .. s.name)
      local h = vim.api.nvim_get_hl(0, { name = s.name })
      check(h.link or type(s.link) == 'function', 'notermguicolors: herdr falls back to links ' .. s.name)
    end
  end
  vim.o.termguicolors = true
  vim.api.nvim_set_hl(0, 'SpecForgeTab', {})
  vim.api.nvim_set_hl(0, 'SpecForgeKey', {})
  vim.api.nvim_exec_autocmds('ColorScheme', {})
end)

case('U13: ? opens the help page: quick start first, then keys, colours and words', function()
  setup()
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  press('?')
  local win = vim.api.nvim_get_current_win()
  local cfg = vim.api.nvim_win_get_config(win)
  check(cfg.relative ~= '', 'a float')
  local title = type(cfg.title) == 'table' and cfg.title[1][1] or cfg.title
  eq(title, ' SpecForge help ', 'title')
  eq(vim.api.nvim_win_get_cursor(win)[1], 1, 'cursor on line 1')
  local ls = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local hl, _, rows = ui.help(vim.api.nvim_win_get_width(win))
  eq(ls, hl, 'the page is ui.help at the float width')
  local seps = {}
  for _, r in ipairs(rows) do
    seps[#seps + 1] = { row = r, title = vim.trim(ls[r]:match('^──── (.-) ─') or '') }
  end
  eq(vim.tbl_map(function(x)
    return x.title
  end, seps), { 'Quick start', 'Keys', 'Colours', 'Words' }, 'parts')
  local all = flat(table.concat(ls, ' '))
  for _, step in ipairs(ui.QUICK_START) do
    check(all:find(flat(step), 1, true), 'step shown: ' .. step)
  end
  press(']]')
  eq(vim.api.nvim_win_get_cursor(0)[1], seps[1].row, ']] to the first part')
  press(']]')
  eq(vim.api.nvim_win_get_cursor(0)[1], seps[2].row, ']] to the next part')
  press('[[')
  eq(vim.api.nvim_win_get_cursor(0)[1], seps[1].row, '[[ back')
  for _, k in ipairs({ 'q', '?', '<Esc>' }) do
    if k ~= 'q' then
      vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
      press('?')
    end
    local w = vim.api.nvim_get_current_win()
    press(vim.keycode(k))
    check(not vim.api.nvim_win_is_valid(w), k .. ' closes')
  end
  teardown()
end)

case('U14: the README has the same quick start and every view key', function()
  local f = assert(io.open(ROOT .. '/README.md', 'rb'))
  local readme = f:read('*a')
  f:close()
  local qs = readme:match('## Quick start\n(.-)\n##')
  check(qs, 'a Quick start section')
  local steps = {}
  for _, l in ipairs(vim.split(qs, '\n')) do
    local first = l:match('^%d%. (.*)')
    if first then
      steps[#steps + 1] = first
    elseif l:match('^   %S') and #steps > 0 then
      steps[#steps] = steps[#steps] .. ' ' .. vim.trim(l)
    elseif l == '' and #steps >= 4 then
      break
    end
  end
  steps = vim.tbl_map(function(x)
    return flat((x:gsub('`([^`]+)`', '[%1]')))
  end, steps)
  local want = vim.tbl_map(function(s)
    return flat((s:gsub('vim%.g%.specforge', '[vim.g.specforge]'):gsub("agent = { kind = 'claude' }",
      "[agent = { kind = 'claude' }]")))
  end, ui.QUICK_START)
  eq(steps, want, 'the README steps are the help page steps')
  -- Review 1 B2 (Review 2 R2-1): step 2 says Start with agent needs agent.kind.
  check(ui.QUICK_START[2]:find('vim.g.specforge', 1, true) and ui.QUICK_START[2]:find("agent = { kind = '", 1, true),
    'step 2 names agent.kind: ' .. ui.QUICK_START[2])
  local help = table.concat(ui.help(84), '\n')
  for _, view in ipairs({ 'Dashboard', 'Inbox', 'Rules', 'Audit' }) do
    for _, kw in ipairs(ui.view_keys(view)) do
      for k in kw[1]:gmatch('[^/%-]+') do
        if k ~= '1' and k ~= '9' then
          check(readme:find('`' .. k .. '`', 1, true), 'README names ' .. view .. ' key ' .. k)
        end
      end
      check(help:find('[' .. kw[1] .. ']', 1, true), 'help names ' .. view .. ' key ' .. kw[1])
    end
  end
end)

case('U15: audit rows mark question, reply, judge and outcome; judge rows name their rule', function()
  local function row(head, outcome)
    return audit.row_text({ head = vim.tbl_extend('keep', head, { time = os.time(), project = '/p/proj',
      feature = '002', agent = { name = 'claude' }, question = 'Shall I go on?', item = 'waiting' }),
      outcome_text = outcome })
  end
  local function grp(text, marks, g)
    for _, m in ipairs(marks) do
      if m[3] == g then
        return text:sub(m[1] + 1, m[2])
      end
    end
  end
  local t, m = row({ type = 'authorized', authorized_by = 'developer', answer = { value = 'Yes.' } }, 'confirmed')
  eq(grp(t, m, ui.QUESTION), 'Shall I go on?', 'question marked')
  eq(grp(t, m, ui.REPLY), 'Yes.', 'reply marked')
  eq(grp(t, m, ui.OK), 'confirmed', 'confirmed in Ok')
  t, m = row({ type = 'decision', judge = { mode = 'show', outcome = 'proposed', rule = { id = 'S1', list = 'shared' } } })
  eq(grp(t, m, ui.JUDGE), 'judge (show)', 'judge marked')
  check(vim.endswith(t, 'proposed · S1 built-in'), 'judge row ends with S1 built-in: ' .. t)
  t, m = row({ type = 'authorized', authorized_by = 'judge', answer = { value = 'Yes.' },
    judge = { mode = 'auto', rule = { id = 'P1', list = 'project' } } }, 'auto · not confirmed')
  eq(grp(t, m, ui.WARN), 'not confirmed', 'not confirmed in Warn')
  check(vim.endswith(t, 'auto · not confirmed · P1'), 'auto row names P1: ' .. t)
  -- Review 1 B1: a row too wide for the window keeps its outcome and rule
  -- on the first line; the quoted texts go on an indented second line.
  local long = { head = { type = 'authorized', authorized_by = 'judge', project = '/p/proj',
    feature = '002-progress', agent = { name = 'codex' }, item = 'waiting',
    question = 'Shall I continue with the next task of the plan, which is the export command?', time = '2026-12-22T07:30:00Z',
    answer = { value = 'Yes, continue with the next task as planned.' },
    judge = { mode = 'auto', rule = { id = 'S1', list = 'shared' } } }, outcome_text = 'auto · not confirmed' }
  for _, w in ipairs(WIDTHS) do
    local parts = audit.row_lines(long, w)
    eq(#parts, 2, 'two lines at ' .. w)
    local l1, m1, l2, m2 = parts[1][1], parts[1][2], parts[2][1], parts[2][2]
    if w >= 60 then
      check(vim.endswith(l1, 'auto · not confirmed · S1 built-in'), 'outcome and rule whole at ' .. w .. ': ' .. l1)
      eq(grp(l1, m1, ui.WARN), 'not confirmed', 'outcome marked at ' .. w)
    end
    check(l1:find('auto · not confirm', 1, true), 'outcome on line 1 at ' .. w .. ': ' .. l1)
    check(vim.startswith(l2, '    proj / 002-progress  codex  "Sh'), 'place and quote indented at ' .. w .. ': ' .. l2)
    eq(grp(l2, m2, ui.QUESTION):sub(1, 2), 'Sh', 'question marked at ' .. w)
    check(vim.fn.strdisplaywidth(l1) <= w and vim.fn.strdisplaywidth(l2) <= w, 'fits ' .. w)
  end
  eq(#audit.row_lines(long, 400), 1, 'one line when it fits')
  -- Review 2 R2-2: a rule row is cut at the width, as before.
  local rule_e = { head = { type = 'rule', action = 'save', time = '2026-12-22T07:30:00Z',
    after = { id = 'P3', kind = string.rep('asks whether to go on ', 4), reply = string.rep('Yes, go on. ', 6) } } }
  for _, w in ipairs(WIDTHS) do
    local parts = audit.row_lines(rule_e, w)
    eq(#parts, 1, 'a rule row stays one line at ' .. w)
    check(vim.fn.strdisplaywidth(parts[1][1]) <= w and parts[1][1]:find('…$'), 'cut at ' .. w .. ': ' .. parts[1][1])
  end
end)

case('U16: S1 is tagged built-in in the rules view and the inbox; rules come in their lists', function()
  setup()
  assert(rules.save('shared', { kind = 'asks about the weather', reply = 'Sunny.', plan = false }))
  assert(rules.save(rules.key_for(PROJ), { kind = 'asks which file', reply = 'main.lua.', plan = false }))
  rules.open_view()
  local ls, ms = read_buf(rules._view.buf)
  local t = titles(ls)
  eq({ t[1], t[2], t[3] }, { 'Built-in', 'All projects', vim.fs.basename(PROJ) }, 'lists in order')
  local s1
  for i, l in ipairs(ls) do
    if l:find('S1 built-in', 1, true) then
      s1 = groups_on(ms, i)[ui.BUILTIN]
    end
  end
  check(s1, 'S1 built-in marked in the rules view')
  rules.close_view()
  -- The dashboard's "Judge replied" line (auto in proj2).
  FJ.script = { { match = 'U16', result = { waiting = true, question = 'Shall I continue?', rule = 'S1',
    reason = 'fits S1' } } }
  F.finish('w3:p1', 'idle', screen('Shall I continue?', 'U16'))
  local ok = vim.wait(4000, function()
    dashboard._render()
    return T.has('with S1 built-in')
  end, 20)
  check(ok, 'the dashboard names S1 built-in\n' .. T.text())
  teardown()
end)

case('U21: a turn the judge does not list is still in the audit, with the judge\'s reason', function()
  setup()
  local function unlisted(tag)
    local got
    wait_until(function()
      for _, r in ipairs(records({ project = PROJ, type = 'decision' })) do
        if type(r.judge) == 'table' and (r.judge.reason or ''):find(tag, 1, true) then
          got = r
        end
      end
      return got
    end, 4000, 'unlisted record ' .. tag)
    return got
  end
  -- The judge says "not waiting".
  FJ.script = { { match = 'U21a', result = { waiting = false, reason = 'U21a only reports progress' } } }
  F.finish('w1:p1', 'idle', claude_screen({ 'All done.' }, { 'U21a', '' }))
  local r = unlisted('U21a')
  eq(r.judge.outcome, 'not_waiting', 'outcome')
  eq(r.judge.reason_code, 'judge_not_waiting', 'code')
  eq(r.agent.pane_id, 'w1:p1', 'the turn')
  eq(waiting('w1:p1'), nil, 'not listed')
  -- The judge fails while the adapter read nothing.
  FJ.script = { { match = 'U21b', err = 'U21b boom' } }
  F.finish('w1:p1', 'idle', claude_screen({ 'Done again.' }, { 'U21b', '' }))
  r = unlisted('U21b')
  eq(r.judge.outcome, 'failed', 'outcome')
  eq(r.judge.reason_code, 'judge_error', 'code')
  eq(waiting('w1:p1'), nil, 'not listed')
  -- The audit view shows both, with the reason.
  audit.open_view({})
  local text = table.concat(vim.api.nvim_buf_get_lines(audit._view.buf, 0, -1, false), '\n')
  local flat = text:gsub('\n%s+', ' ')
  check(flat:find('judge: U21a only reports progress', 1, true), text)
  check(flat:find('judge: the judge failed: U21b boom', 1, true), text)
  check(audit.reason_text('judge_not_waiting') == 'the judge found no question waiting', 'reason text')
  -- Review 1 L2: after a restart a failed turn is judged again; a turn the
  -- judge found not waiting is not.
  local function restart()
    dashboard.close()
    inbox.stop()
    policy._reset()
    T.open_dashboard()
  end
  FJ.script = { { match = 'U21b', result = { waiting = true, question = 'Done again.', reason = 'U21b asks' } } }
  local calls = #FJ.calls
  restart()
  wait_until(function()
    return waiting('w1:p1') ~= nil
  end, 5000, 'the failed turn judged again after a restart')
  check(#FJ.calls > calls, 'judged again')
  FJ.script = { { match = 'U21c', result = { waiting = false, reason = 'U21c only reports progress' } } }
  F.finish('w1:p1', 'idle', claude_screen({ 'All done again.' }, { 'U21c', '' }))
  unlisted('U21c')
  calls = #FJ.calls
  restart()
  vim.wait(2500)
  local again = 0
  for i = calls + 1, #FJ.calls do
    again = again + (table.concat(FJ.calls[i].screen, '\n'):find('U21c', 1, true) and 1 or 0)
  end
  eq(again, 0, 'not judged again after a restart')
  eq(waiting('w1:p1'), nil, 'still not listed')
  teardown()
end)

case('Perf: the dashboard builds in under 50 ms with 10 projects and 30 features', function()
  setup()
  for i = 1, 8 do
    local feats = {}
    for k = 1, 3 do
      feats[k] = string.format('%03d-f%d', k, i)
    end
    register(make_checkout('perf' .. i, { features = feats }))
  end
  local done
  dashboard._refresh_all('full', function()
    done = true
  end)
  wait_until(function()
    return done
  end, 10000, 'all observed')
  eq(#S.order >= 10, true, 'ten projects')
  T.expand_all()
  local times = {}
  for k = 1, 5 do
    local t0 = uv.hrtime()
    dashboard._build()
    times[k] = (uv.hrtime() - t0) / 1e6
  end
  table.sort(times)
  io.stdout:write(string.format('      note: build() median %.1f ms (%d projects, 80 columns: headless)\n', times[3], #S.order))
  check(times[3] < 50, 'build under 50 ms: ' .. times[3])
  teardown()
end)

---------------------------------------------------------------------------
-- US4: one judge, every tab (U17–U20)
---------------------------------------------------------------------------

local CHILD = { n = 0 }

--- Start the second Neovim: it takes the locks of `take` and judges there.
local function start_child(take)
  CHILD.n = CHILD.n + 1
  local dir = TMP .. '/child' .. CHILD.n
  vim.fn.mkdir(dir .. '/cmd', 'p')
  write(dir .. '/cfg.json', vim.json.encode(vim.g.specforge))
  CHILD.dir, CHILD.cmds = dir, 0
  CHILD.out = {}
  CHILD.dbg = dir .. '/out.txt'
  CHILD.proc = vim.system({ vim.v.progpath, '--headless', '--clean', '-l', ROOT .. '/tests/fixtures/judge_holder.lua' }, {
    env = { SF_ROOT = ROOT, SF_CFG = dir .. '/cfg.json', SF_CMD = dir .. '/cmd', SF_READY = dir .. '/ready',
      SF_TAKE = table.concat(take, '\n'), HERDR_PANE_ID = 'w9:p1', SF_PARENT = tostring(vim.fn.getpid()) },
    stdout = function(_, d)
      CHILD.out[#CHILD.out + 1] = d
    end,
    stderr = function(_, d)
      CHILD.out[#CHILD.out + 1] = d
    end,
  })
  local ok = vim.wait(8000, function()
    return uv.fs_stat(dir .. '/ready') ~= nil
  end, 20)
  check(ok, 'second Neovim ready: ' .. table.concat(CHILD.out, ''))
end

--- Run Lua in the second Neovim; waits until it ran (`nowait`: code that
--- exits the second Neovim).
local function in_child(code, nowait)
  CHILD.cmds = CHILD.cmds + 1
  local done = CHILD.dir .. '/cmd/' .. CHILD.cmds .. '.done'
  write(CHILD.dir .. '/cmd/' .. CHILD.cmds .. '.lua', nowait and code
    or (code .. '\nio.open(' .. vim.inspect(done) .. ", 'w'):close()\n"))
  if not nowait then
    wait_until(function()
      return uv.fs_stat(done) ~= nil
    end, 15000, 'the second Neovim ran command ' .. CHILD.cmds .. '\n' .. table.concat(CHILD.out, ''))
  end
end

stop_child = function(signal)
  if CHILD.proc then
    pcall(function()
      CHILD.proc:kill(signal or 15)
    end)
    pcall(function()
      CHILD.proc:wait(3000)
    end)
    CHILD.proc = nil
  end
end

local function header()
  dashboard._render()
  for _, l in ipairs(T.lines()) do
    if l:find('^judge: ') then
      return l
    end
  end
  return ''
end

local RUNS = tonumber(vim.env.SPECFORGE_RUNS) or 1

case('U17: each header says where the judge runs; a released or killed holder is no longer named', function()
  for run = 1, RUNS do
    setup({ before_open = function()
      start_child({ PROJ })
    end })
    local name, name2 = vim.fs.basename(PROJ), vim.fs.basename(PROJ2)
    wait_until(function()
      return header():find('judge: in the bibref tab (show for ' .. name .. ')', 1, true) ~= nil
    end, 5000, 'run ' .. run .. ': named the other tab: ' .. header())
    check(header():find('not started for ' .. name2, 1, true), 'proj2 not started: ' .. header())
    in_child("require('specforge.judgelock').release()")
    wait_until(function()
      return not header():find('bibref', 1, true)
    end, 5000, 'released: no longer named: ' .. header())
    in_child("require('specforge.judgelock').acquire(" .. vim.inspect(PROJ) .. ')')
    wait_until(function()
      return header():find('bibref', 1, true) ~= nil
    end, 5000, 'taken again')
    stop_child(9)
    wait_until(function()
      return not header():find('bibref', 1, true)
    end, 5000, 'killed: no longer named: ' .. header())
    teardown()
  end
end)

--- The second Neovim judges w2:p1's turn (not recognised by the codex
--- adapter): the fake judge proposes the shared rule S2's reply.
local function shared_turn(tag)
  assert(rules.save('shared', { kind = 'asks whether to go on', reply = 'Yes, go on.', plan = false }))
  in_child(string.format([[FJ.script = { { match = %q, result = { waiting = true, question = 'Tell me whether to go on.',
    rule = 'S2', reason = 'fits S2', kind = 'asks whether to go on' } } }]], tag))
  local calls = #FJ.calls
  F.finish('w2:p1', 'idle', screen('Tell me whether to go on.', tag))
  local want = F.agent_of('w2:p1').completion_seq
  wait_until(function()
    local it = waiting('w2:p1')
    return it and it.completion == want and type(it.decision) == 'table'
  end, 5000, 'listed from the other judge\n' .. table.concat(CHILD.out, ''))
  eq(#FJ.calls, calls, 'never judged here')
  return waiting('w2:p1'), want
end

case('U18: a turn judged in the other Neovim is listed here with its decision', function()
  for run = 1, RUNS do
    setup({ before_open = function()
      start_child({ PROJ })
    end })
    local it, completion = shared_turn('U18-' .. run)
    eq(it.decision.outcome, 'proposed', 'run ' .. run .. ': the same proposal')
    check(it.shared, 'shared')
    dashboard._render()
    check(T.has('1 waiting'), 'the agent counts waiting\n' .. T.text())
    local ls = open_inbox('w2:p1')
    check(table.concat(ls, '\n'):find('read by: fake judge (in the bibref tab)', 1, true),
      'details say where\n' .. table.concat(ls, '\n'))
    local mine = vim.tbl_filter(function(r)
      return r.project == PROJ and r.agent and r.agent.pane_id == 'w2:p1' and r.agent.completion == completion
    end, records({ type = 'decision' }))
    eq(#mine, 1, 'one decision record (the other Neovim\'s)')
    stop_child(15)
    teardown()
  end
end)

case('U18c: a turn the other judge could not quote is listed here as question not read', function()
  setup({ before_open = function()
    start_child({ PROJ })
  end })
  -- Review 1 L1: the holder's judge says waiting, but its question is not
  -- on the screen word for word; the holder lists "question not read".
  in_child([[FJ.script = { { match = 'U18c', result = { waiting = true, question = 'Is this nowhere on screen?',
    reason = 'asks', kind = 'asks something' } } }]])
  local calls = #FJ.calls
  F.finish('w2:p1', 'idle', screen('Tell me whether to go on.', 'U18c'))
  local want = F.agent_of('w2:p1').completion_seq
  wait_until(function()
    local it = waiting('w2:p1')
    return it and it.completion == want and type(it.decision) == 'table'
  end, 5000, 'listed from the other judge\n' .. table.concat(CHILD.out, ''))
  eq(#FJ.calls, calls, 'never judged here')
  local it = waiting('w2:p1')
  eq(it.decision.reason_code, 'question_not_found', 'the holder\'s decision')
  check(it.shared, 'shared')
  local ls = open_inbox('w2:p1')
  check(table.concat(ls, '\n'):find('question not read · [f] pane', 1, true), table.concat(ls, '\n'))
  -- Review 1 L4: at 40 columns the status line wraps; where the judge runs stays.
  set_width(inbox._view.buf, 40)
  ls = open_inbox('w2:p1')
  local flat40 = table.concat(ls, '\n'):gsub('\n%s*', ' ')
  check(flat40:find('read by: fake judge (in the bibref tab)', 1, true), table.concat(ls, '\n'))
  for _, l in ipairs(ls) do
    check(vim.fn.strdisplaywidth(l) <= 40 and not l:find('…$'), 'whole at 40: ' .. l)
  end
  stop_child(15)
  teardown()
end)

case('U18b: a turn of a project registered here only after the decision is listed then', function()
  for run = 1, RUNS do
    setup({ before_open = function()
      start_child({ PROJ })
    end })
    -- Only the second Neovim knows proj3 when the turn ends.
    local marker = CHILD.dir .. '/registered'
    in_child(string.format([[assert(require('specforge.registry').add(%q))
      FJ.script = { { match = 'U18b', result = { waiting = true, question = 'Tell me whether to go on.',
        reason = 'no rule fits', kind = 'asks whether to go on' } } }
      require('specforge.dashboard')._refresh_all('full', function()
        io.open(%q, 'w'):close()
      end)]], PROJ3, marker))
    wait_until(function()
      return uv.fs_stat(marker) ~= nil
    end, 10000, 'proj3 observed there')
    local calls = #FJ.calls
    F.finish('w6:p1', 'idle', screen('Tell me whether to go on.', 'U18b-' .. run))
    local want = F.agent_of('w6:p1').completion_seq
    local decided_there = vim.wait(5000, function()
      return vim.iter(records({ type = 'decision' })):any(function(r)
        return r.project == PROJ3 and r.agent and r.agent.pane_id == 'w6:p1' and r.agent.completion == want
      end)
    end, 20)
    check(decided_there, 'run ' .. run .. ': the other Neovim decided\n' .. table.concat(CHILD.out, ''))
    check(waiting('w6:p1') == nil, 'not listed here while proj3 is unknown')
    vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
    press('r') -- registered here now
    wait_until(function()
      local it = waiting('w6:p1')
      return it and it.completion == want and type(it.decision) == 'table'
    end, 5000, 'listed after the registration')
    eq(#FJ.calls, calls, 'never judged here')
    stop_child(15)
    teardown()
  end
end)

case('U19: answering a shared item works here like anywhere, once', function()
  for run = 1, RUNS do
    setup({ before_open = function()
      start_child({ PROJ })
    end })
    local it, completion = shared_turn('U19-' .. run)
    local n_in = #F.all_inputs()
    inbox.open_view('w2:p1')
    inbox._view.sel = 'w2:p1'
    local out
    inbox.accept_selected(function(o)
      out = o
    end)
    wait_until(function()
      return out ~= nil
    end, 5000, 'y done')
    eq(out, 'sent', 'run ' .. run .. ': y sent')
    -- A `sent` record names its `authorized` record by id.
    local all = records()
    local auth_ids, a, s, n_auth = {}, nil, nil, 0
    for i, r in ipairs(all) do
      if r.type == 'authorized' and r.project == PROJ and r.agent and r.agent.pane_id == 'w2:p1'
        and r.agent.completion == completion then
        check(r.authorized_by == 'developer', 'authorized by the developer')
        auth_ids[r.id], a, n_auth = true, a or i, n_auth + 1
      elseif r.type == 'sent' and auth_ids[r.id] then
        s = s or i
      end
    end
    eq(n_auth, 1, 'one authorized record')
    check(a and s and a < s, 'authorized before sent')
    local texts = 0
    for _, inp in ipairs(vim.list_slice(F.all_inputs(), n_in + 1)) do
      texts = texts + ((inp.text or ''):find('Yes, go on.', 1, true) and 1 or 0)
    end
    eq(texts, 1, 'the agent got the line once')
    local _ = it
    F.work('w2:p1')
    wait_until(function()
      return inbox.item_for('w2:p1') == nil
    end, 5000, 'gone when the agent works')
    stop_child(15)
    teardown()
  end
end)

case('U20: the shared item follows a re-judge; after the holder exits this Neovim judges, never twice', function()
  for run = 1, RUNS do
    setup({ before_open = function()
      start_child({ PROJ })
    end })
    local _, completion = shared_turn('U20-' .. run)
    -- A rule change in the other Neovim re-judges the turn to asked.
    in_child([[FJ.script = { { match = 'Tell me whether', result = { waiting = true, question = 'Tell me whether to go on.',
      rule = vim.NIL, reason = 'no rule fits', kind = 'asks whether to go on' } } }
      assert(require('specforge.rules').save('shared', { kind = 'asks about the moon', reply = 'Round.', plan = false }))]])
    wait_until(function()
      local it = waiting('w2:p1')
      return it and type(it.decision) == 'table' and it.decision.outcome == 'asked'
    end, 6000, 'run ' .. run .. ': follows the new decision\n' .. table.concat(CHILD.out, ''))
    -- The holder exits; another turn makes this Neovim the judge.
    in_child("require('specforge.judgelock').release() os.exit(0)", true)
    pcall(function()
      CHILD.proc:wait(3000)
    end)
    CHILD.proc = nil
    local calls = #FJ.calls
    FJ.script = { { match = 'U20b', result = { waiting = true, question = 'Which file?', rule = vim.NIL,
      reason = 'judged here' } } }
    finish_screen('w1:p2', screen('Which file?', 'U20b'))
    decided('w1:p2')
    eq(#FJ.calls, calls + 1, 'the other turn judged here')
    local it = waiting('w2:p1')
    check(it and it.completion == completion and type(it.decision) == 'table', 'the shared item stays listed')
    vim.wait(500)
    local judged_shared = 0
    for _, c in ipairs(FJ.calls) do
      judged_shared = judged_shared + (table.concat(c.screen or {}, '\n'):find('U20-' .. run, 1, true) and 1 or 0)
    end
    eq(judged_shared, 0, 'the shared turn never judged here')
    teardown()
  end
end)

---------------------------------------------------------------------------
-- Run
---------------------------------------------------------------------------

local only = vim.env.SPECFORGE_ONLY
for _, c in ipairs(CASES) do
  if not only or c[1]:find(only, 1, true) then
    T.test(c[1], c[2])
  end
end
stop_child(9)
T.report()
