-- Headless acceptance runner for Feature 006 (Human Inbox).
--   nvim --headless --clean -l tests/inbox.lua
-- Cases I1–I9 and A1 of specs/006-inbox/quickstart.md. Uses isolated
-- editor state (the audit files go to a temporary XDG_STATE_HOME), scratch
-- git checkouts, synthetic screens and the scripted fake Herdr server of
-- tests/support.lua. The real Herdr is never reached, and no real agent
-- output is used. Exits nonzero on any failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfi-XXXXXX')))
-- Isolation (constitution V), before any SpecForge module loads: Herdr sets
-- these in every pane, and tests must never reach that session.
vim.env.HERDR_SOCKET_PATH = TMP .. '/herdr.sock'
vim.env.HERDR_PANE_ID = nil
vim.env.XDG_STATE_HOME = TMP .. '/state'
vim.opt.runtimepath:prepend(ROOT)
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.columns, vim.o.lines = 240, 80

local T = dofile(ROOT .. '/tests/support.lua')
local herdr = require('specforge.herdr')
local dashboard = require('specforge.dashboard')
local inbox = require('specforge.inbox')
local audit = require('specforge.audit')
local S, SEP, STATE = T.S, T.SEP, T.STATE
local check, eq, wait_until, test = T.check, T.eq, T.wait_until, T.test
local fake_herdr, make_checkout, register = T.fake_herdr, T.make_checkout, T.register
local pane, snapshot = T.pane, T.snapshot
local text, has, open_dashboard, goto_row, press = T.text, T.has, T.open_dashboard, T.goto_row, T.press

---------------------------------------------------------------------------
-- Scripted dialogs and notices
---------------------------------------------------------------------------

local ESC = {}
local UI = { queue = {}, prompts = {} }

local function answer(...)
  for _, a in ipairs({ ... }) do
    UI.queue[#UI.queue + 1] = a
  end
end

local function next_answer(kind, opts, items)
  UI.prompts[#UI.prompts + 1] = { kind = kind, prompt = opts.prompt, items = items }
  local a = table.remove(UI.queue, 1)
  if type(a) == 'function' then
    a = a() -- runs while the dialog is open (between opening and confirming)
  end
  if a == nil then
    UI.unexpected = (UI.unexpected or '') .. kind .. ': ' .. tostring(opts.prompt) .. '\n'
    return nil
  end
  return a ~= ESC and a or nil
end

vim.ui.input = function(opts, cb)
  local a = next_answer('input', opts)
  vim.schedule(function()
    cb(a)
  end)
end

vim.ui.select = function(items, opts, cb)
  local a = next_answer('select', opts, items)
  vim.schedule(function()
    cb(a)
  end)
end

local NOTES = {}
vim.notify = function(msg)
  NOTES[#NOTES + 1] = msg
end

local function noted(s)
  for _, n in ipairs(NOTES) do
    if n:find(s, 1, true) then
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Fixture
---------------------------------------------------------------------------

local A = make_checkout('alpha')
local B = make_checkout('beta')
local F -- the current fake server

local CLAUDE_PERM = table.concat({
  '✻ Thinking… (3s)',
  '',
  '╭──────────────────────────────────────────────────────╮',
  '│ Bash command                                         │',
  '│                                                      │',
  '│   git push origin 006-inbox                          │',
  '│   Push the branch                                    │',
  '│                                                      │',
  '│ Do you want to proceed?                              │',
  '│ ❯ 1. Yes                                             │',
  "│   2. Yes, and don't ask again for git push commands  │",
  '│   3. No, and tell Claude what to do differently (esc)│',
  '╰──────────────────────────────────────────────────────╯',
}, '\n')

-- The newer permission layout: a rule above, a tip line, dashed rules
-- around the command, no box (dogfooding 006 F2). Synthetic.
local CLAUDE_PERM2 = table.concat({
  '● Removing a scratch file',
  '',
  '────────────────────────────────────────────────────────',
  ' Bash command',
  ' Tip: a hint line from the agent',
  ' Remove the scratch file',
  ' ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌',
  ' rm scratch.txt',
  ' ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌',
  ' Do you want to proceed?',
  ' ❯ 1. Yes',
  '   2. Yes, and always allow access to this folder',
  '   3. No',
  '',
  ' Esc to cancel · Tab to amend',
}, '\n')

local CLAUDE_MULTI = table.concat({
  ' ☐ Storage',
  '',
  'Which database should we use?',
  '',
  '❯ 1. Postgres',
  '     Relational, mature',
  '  2. SQLite',
  '     Embedded',
  '  3. Type something.',
  '',
  'Enter to select · ↑/↓ to navigate · Esc to cancel',
}, '\n')

-- A multi-select menu: numbers only tick boxes (dogfooding 006 F5). Synthetic.
local CLAUDE_MULTISELECT = table.concat({
  'Which toppings do you want? Select all that apply.',
  '',
  '❯ 1. [ ] Cheese',
  '  2. [✔] Olives',
  '  3. [ ] Type something',
  '  4. Submit',
  '',
  'Enter to select · ↑/↓ to navigate · Esc to cancel',
}, '\n')

local LINE_YN = 'Working on it...\n\nDo you want to proceed? [y/n]\n> '

local function context(n, tag)
  local out = {}
  for i = 1, n do
    out[i] = string.format('ctx line %02d %s', i, tag or 'CONTEXT-ONLY')
  end
  return table.concat(out, '\n')
end

--- A snapshot whose agents carry state_change_seq (and agent_session).
local function snap(panes)
  local s = snapshot(panes)
  for _, a in ipairs(s.agents) do
    a.state_change_seq = 1
  end
  return s
end

local function agent_entry(id)
  for _, a in ipairs(F.snapshot.agents) do
    if a.pane_id == id then
      return a
    end
  end
end

--- Change an agent as Herdr would: a state change bumps state_change_seq.
--- f = {status, bump, terminal_id, session, event (default true)}.
local function set_agent(id, f)
  local p, a = F.find_pane(id), agent_entry(id)
  if f.status then
    p.agent_status, a.agent_status = f.status, f.status
    a.state_change_seq = a.state_change_seq + 1
  end
  if f.bump then
    a.state_change_seq = a.state_change_seq + 1
  end
  if f.terminal_id then
    p.terminal_id = f.terminal_id
  end
  if f.session then
    p.agent_session = { value = f.session }
  end
  if f.event ~= false then
    F.emit('pane.agent_status_changed', { pane_id = id })
  end
end

local function remove_pane(id)
  local s = F.snapshot
  s.panes = vim.tbl_filter(function(p)
    return p.pane_id ~= id
  end, s.panes)
  s.agents = vim.tbl_filter(function(a)
    return a.pane_id ~= id
  end, s.agents)
  F.emit('pane.closed', { pane_id = id })
end

local function item(id)
  return inbox.item_for(id)
end

local function ready(id, seq)
  local it = item(id)
  return it and it.parse and it.parse.understood and (not seq or it.seq == seq) and it or nil
end

local function wait_ready(id, seq, msg)
  wait_until(function()
    return ready(id, seq)
  end, 3000, msg or ('item ' .. id .. ' parsed'))
  return item(id)
end

--- Bump the agent's episode (blocked again, seq + 1) and wait for the new
--- item to be parsed; check(it) may add a condition.
local function reblock(id, cond)
  local seq = item(id) and item(id).seq or 0
  set_agent(id, { bump = true })
  wait_until(function()
    local it = item(id)
    return it and it.seq > seq and it.parse and (not cond or cond(it))
  end, 3000, 'new episode of ' .. id)
  return item(id)
end

local function inputs(id)
  return F.inputs[id] or {}
end

local function total_inputs()
  return #F.all_inputs()
end

local function entries(filter)
  return (audit.entries(filter or {}))
end

--- Every byte of every file under the state folder.
local function stored_bytes()
  local out = {}
  for name, typ in vim.fs.dir(STATE, { depth = 20 }) do
    if typ == 'file' then
      local f = io.open(STATE .. '/' .. name, 'rb')
      if f then
        out[#out + 1] = f:read('*a')
        f:close()
      end
    end
  end
  return table.concat(out, '\n')
end

--- Panes: c (claude, alpha 004-b), l (fakeagent → line, beta 003-a),
--- g (codex, no adapter, alpha, feature unknown). The IDs sort in reverse
--- of the blocking order of I1.
local C, L, G = 'w3:p1', 'w2:p1', 'w1:p1'

local function setup(opts)
  opts = opts or {}
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  NOTES = {}
  local cfg = { inbox = { adapters = { fakeagent = 'line' } } }
  if opts.inbox then
    cfg.inbox = vim.tbl_deep_extend('force', cfg.inbox, opts.inbox)
  end
  vim.g.specforge = cfg
  register(A)
  register(B)
  local st = opts.status or 'blocked'
  local panes = {
    pane(C, 'w3', { agent = 'claude', status = st, cwd = A, token = '004-b' }),
    pane(L, 'w2', { agent = 'fakeagent', status = st, cwd = B, token = '003-a' }),
    pane(G, 'w1', { agent = 'codex', status = st, cwd = A, labels = { blocked = 'Waiting for approval' } }),
  }
  F = fake_herdr({ snapshot = snap(panes), screens = {
    [C] = { visible = context(60) .. '\n' .. CLAUDE_PERM },
    [L] = { visible = context(60) .. '\n' .. LINE_YN },
    [G] = { visible = context(60) .. '\nsome screen\n' },
  } })
  F.start()
  open_dashboard()
  if st == 'blocked' and not opts.nowait then
    wait_ready(C)
    wait_ready(L)
  end
end

--- Open the inbox view with i from the dashboard and select pane `id`.
local function open_inbox(id)
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  press('i')
  local v = inbox._view
  check(v.buf and vim.api.nvim_buf_is_valid(v.buf), 'inbox view opened')
  if id then
    v.sel = id
    inbox._render_view()
  end
  vim.api.nvim_set_current_win(vim.fn.bufwinid(v.buf))
end

local function view_text()
  local v = inbox._view
  return v.buf and table.concat(vim.api.nvim_buf_get_lines(v.buf, 0, -1, false), '\n') or ''
end

local function view_has(s)
  return view_text():find(s, 1, true) ~= nil
end

--- Press a key in the inbox view.
local function key(k)
  vim.api.nvim_set_current_win(vim.fn.bufwinid(inbox._view.buf))
  press(k)
end

---------------------------------------------------------------------------
-- A1: the presets on synthetic screens
---------------------------------------------------------------------------

test('A1: claude and line presets on synthetic screens', function()
  local claude = require('specforge.adapters.claude')
  local line = require('specforge.adapters.line')
  local function lines(s)
    return vim.split(s, '\n', { plain = true })
  end
  -- Permission menu.
  local p = claude.read(lines(CLAUDE_PERM))
  check(p.understood, 'permission menu understood')
  eq(p.question, 'Bash command\ngit push origin 006-inbox\nPush the branch\nDo you want to proceed?',
    'permission question with its command')
  eq(#p.choices, 3, 'three options')
  eq(p.choices[2], { id = '2', label = "Yes, and don't ask again for git push commands" }, 'second option')
  eq(p.free_text, false, 'no free text without a type-something option')
  eq(claude.deliver(p, { kind = 'choice', id = '2' }), { { keys = { '2' } } }, 'choice by its number key')
  check(claude.deliver(p, { kind = 'text', text = 'x' }) == nil, 'no free text on a permission menu')
  -- The newer permission layout: rules and the tip line left out.
  local p2 = claude.read(lines(CLAUDE_PERM2))
  check(p2.understood, 'newer permission menu understood')
  eq(p2.question, 'Bash command\nRemove the scratch file\nrm scratch.txt\nDo you want to proceed?',
    'newer permission question')
  eq(#p2.choices, 3, 'three options in the newer layout')
  -- A multi-select menu is not answered from the inbox.
  check(not claude.read(lines(CLAUDE_MULTISELECT)).understood, 'multi-select menu not understood')
  -- A numbered list with no menu cursor is not a menu (Review 1 L1).
  check(not claude.read(lines('Steps to take:\n1. Read the spec\n2. Write the plan\n3. Run tests\n\n> ')).understood,
    'a plain numbered list is not understood')
  -- "Other …" is an ordinary option, not free text (Review 1 L2).
  local other = claude.read(lines('Which approach?\n\n❯ 1. Rewrite\n  2. Other approach: patch\n'))
  check(other.understood and other.free_text == false, '"Other" does not turn on free text')
  -- Multiple choice with "Type something".
  p = claude.read(lines(CLAUDE_MULTI))
  check(p.understood, 'multiple choice understood')
  eq(p.question, 'Which database should we use?', 'multiple-choice question')
  eq(vim.tbl_map(function(c) return c.label end, p.choices), { 'Postgres', 'SQLite', 'Type something.' }, 'labels')
  eq(p.free_text, { multiline = false }, 'free text through the type-something option')
  eq(claude.deliver(p, { kind = 'text', text = 'DuckDB' }),
    { { keys = { '3' } }, { text = 'DuckDB' }, { keys = { 'Enter' } } }, 'free text steps')
  -- [y/n], plain question, spinner, nothing.
  local yn = line.read(lines(LINE_YN))
  check(yn.understood, '[y/n] understood')
  eq(yn.question, 'Do you want to proceed? [y/n]', 'line question from the lines above the marker')
  eq(yn.choices, { { label = 'yes', id = 'y' }, { label = 'no', id = 'n' } }, 'y/n choices')
  eq(line.deliver(yn, { kind = 'choice', id = 'y' }), { { text = 'y', keys = { 'Enter' } } }, 'y + Enter')
  eq(line.deliver(yn, { kind = 'text', text = 'maybe' }), { { text = 'maybe', keys = { 'Enter' } } }, 'text + Enter')
  local plain = line.read(lines('log output\nWhat should the file be called? '))
  check(plain.understood, 'plain question understood')
  eq(plain.question, 'What should the file be called?', 'question on the input line')
  eq(plain.choices, {}, 'no choices for a plain question')
  eq(plain.free_text, { multiline = false }, 'free text')
  local yN = line.read(lines('Overwrite file? (y/N)'))
  eq(#yN.choices, 2, '(y/N) gives yes and no')
  check(not claude.read(lines(LINE_YN)).understood, 'claude: a y/n line is not a menu')
  check(not claude.read(lines('What should the file be called?')).understood, 'claude: plain question')
  check(not claude.read(lines('✻ Thinking… (12s · esc to interrupt)')).understood, 'claude: spinner')
  check(not line.read(lines('✻ Thinking… (12s · esc to interrupt)')).understood, 'line: spinner')
  check(not claude.read(lines('\n\n')).understood, 'claude: empty screen')
  check(not line.read(lines('\n\n')).understood, 'line: empty screen')
  check(not claude.read(lines('Results:\n  1. first\n  3. third')).understood, 'claude: broken numbering')
end)

---------------------------------------------------------------------------
-- I1: the live list
---------------------------------------------------------------------------

test('I1: every blocked agent listed with its fields, oldest first, updates within 2 s', function()
  setup({ status = 'working' })
  check(#inbox.items() == 0 and not has('Inbox ('), 'no inbox while no agent is blocked')
  set_agent(C, { status = 'blocked' })
  wait_ready(C)
  vim.wait(30)
  set_agent(L, { status = 'blocked' })
  wait_ready(L)
  vim.wait(30)
  set_agent(G, { status = 'blocked' })
  wait_until(function()
    return item(G) and item(G).parse
  end, 2000, 'third item within 2 s')
  local list = inbox.items()
  eq(vim.tbl_map(function(it) return it.pane_id end, list), { C, L, G }, 'oldest first, not by pane ID')
  local c, l, g = item(C), item(L), item(G)
  eq({ c.project, c.feature, c.agent_name }, { A, '004-b', 'claude' }, 'claude item fields')
  eq({ l.project, l.feature, l.agent_name }, { B, '003-a', 'fakeagent' }, 'line item fields')
  eq({ g.project, g.feature, g.agent_name }, { A, 'feature unknown', 'codex' }, 'unknown-kind item fields')
  check(inbox.age(c):match('^%d+s$'), 'waiting time shown')
  eq(inbox.question_start(c), 'Bash command · git push origin 006-inbox · Push the branch · Do you want to proceed?', 'claude question, every line')
  eq(inbox.question_start(l), 'Do you want to proceed? [y/n]', 'line question')
  eq(inbox.question_start(g), 'Waiting for approval', "generic shows Herdr's status text")
  wait_until(function()
    return has('Inbox (3)')
  end, 2000, 'dashboard section')
  check(has('  ! claude · 004-b · '), 'claude line in the section')
  check(has(' · Do you want to proceed?'), 'question start in the section')
  check(has('  ! codex · feature unknown · '), 'unknown feature in the section')
  local first = text():find('Inbox (3)', 1, true)
  local proj = text():find(vim.fs.basename(A), 1, true)
  check(first < proj, 'section above the projects')
  -- An agent goes idle: gone within 2 s.
  set_agent(G, { status = 'idle' })
  wait_until(function()
    return item(G) == nil and has('Inbox (2)')
  end, 2000, 'idle agent removed within 2 s')
  -- Same with the inbox view open (U1): the dashboard stays alive.
  open_inbox(C)
  check(view_has('Inbox — 2 waiting'), 'view lists two')
  local dash = S.buf
  set_agent(L, { status = 'idle' })
  wait_until(function()
    return view_has('Inbox — 1 waiting') and not view_has('fakeagent')
  end, 2000, 'view updated within 2 s')
  check(vim.api.nvim_buf_is_valid(dash) and S.buf == dash, 'dashboard buffer still exists')
  check(vim.fn.bufwinid(dash) ~= -1, 'dashboard still shown above the view')
end)

---------------------------------------------------------------------------
-- I2: details and context, never stored
---------------------------------------------------------------------------

test('I2: opening an item shows question, choices and 15 context lines; context never stored', function()
  setup()
  -- All three blocked together: ordered by pane ID, so G, L, C.
  open_inbox(G)
  wait_until(function()
    return view_has('adapter: generic')
  end, 2000, 'generic item')
  check(view_has('Waiting for approval') and view_has('(question could not be read — press f to answer in the pane)'),
    'generic item')
  check(not view_has('Agent output'), 'no screen text for a question that was not read')
  key('j')
  wait_until(function()
    return view_has('adapter: line') and view_has('ctx line 60')
  end, 2000, 'second item with its context')
  check(view_has('  1  yes') and view_has('[1-2] answer  [t] reply  [s] skip  [f] pane'), 'line item details') -- 019: ui.keys
  key('j')
  wait_until(function()
    return view_has('adapter: claude') and view_has('ctx line 60')
  end, 2000, 'context shown')
  check(view_has('Question (reported by the agent, adapter: claude)'), 'labelled as reported by the agent')
  check(view_has('  Do you want to proceed?'), 'question')
  check(view_has("  2  Yes, and don't ask again for git push commands"), 'numbered choices')
  check(view_has('[1-3] answer  [s] skip  [f] pane'), 'key hint') -- 019: ui.keys
  check(view_has('──── Agent output (not stored) ─'), 'context marked') -- 019: a separator
  -- The 15 lines just above the question on the visible screen: 12
  -- context lines, the spinner, a blank and the box's top.
  check(not view_has('ctx line 48 ') and view_has('ctx line 49 ') and view_has('ctx line 60 '),
    'the 15 lines above the question')
  check(view_has('  ✻ Thinking… (3s)'), 'the line just above the box')
  local reads = vim.tbl_filter(function(r)
    return r.method == 'pane.read' and r.params.source == 'recent'
  end, F.requests)
  eq(#reads, 0, "Herdr's recent source is not used")
  -- Answer one, so the audit trail has a file, then look for context.
  key('k')
  answer('Send')
  key('1')
  wait_until(function()
    return #inputs(L) == 1
  end, 3000, 'answer sent')
  wait_until(function()
    return #entries() == 1 and entries()[1].outcome
  end, 3000, 'recorded')
  check(not stored_bytes():find('ctx line', 1, true), 'no context line in any stored file')
  check(not stored_bytes():find('CONTEXT-ONLY', 1, true), 'no context text stored')
end)

---------------------------------------------------------------------------
-- I3: answering
---------------------------------------------------------------------------

test('I3: choice and free-text answers reach only their pane; cancel sends and records nothing; 10 of 10', function()
  setup()
  -- Each answer makes the agent block again on a new episode (seq + 1).
  F.on_input(C, function()
    set_agent(C, { bump = true })
  end)
  F.on_input(L, function(params)
    if params.keys then
      set_agent(L, { bump = true })
    end
  end)
  open_inbox(C)
  for run = 1, 10 do
    local it = wait_ready(C, nil, 'claude item ready, run ' .. run)
    inbox._view.sel = C
    inbox._render_view()
    local before = #UI.prompts
    answer('Send')
    key('2')
    wait_until(function()
      return #inputs(C) == run
    end, 3000, 'choice delivered, run ' .. run)
    eq(inputs(C)[run], { keys = { '2' } }, 'the adapter steps, run ' .. run)
    eq(#UI.prompts - before, 1, 'one confirmation: 2 keystrokes for a choice')
    local pr = UI.prompts[#UI.prompts].prompt
    check(pr:find('Send to claude: 2 ', 1, true) or pr:find(': 2 Yes', 1, true), 'prompt names agent and answer: ' .. pr)
    wait_until(function()
      return item(C) and item(C).key ~= it.key
    end, 3000, 're-blocked, run ' .. run)
  end
  for run = 1, 10 do
    local it = wait_ready(L, nil, 'line item ready, run ' .. run)
    inbox._view.sel = L
    inbox._render_view()
    local before = #UI.prompts
    answer('use the default ' .. run, 'Send')
    key('t')
    wait_until(function()
      return #inputs(L) == run
    end, 3000, 'text delivered, run ' .. run)
    eq(inputs(L)[run], { text = 'use the default ' .. run, keys = { 'Enter' } }, 'text steps, run ' .. run)
    eq(#UI.prompts - before, 2, 't, the text with Enter, one confirmation: 3 keystrokes plus the text')
    wait_until(function()
      return item(L) and item(L).key ~= it.key
    end, 3000, 're-blocked, run ' .. run)
  end
  eq(#inputs(G), 0, 'nothing sent to the third pane')
  eq(total_inputs(), 20, 'exactly 20 sends')
  wait_until(function()
    local n = 0
    for _, e in ipairs(entries()) do
      n = n + (e.outcome_text == 'confirmed' and 1 or 0)
    end
    return n == 20
  end, 3000, 'all 20 confirmed')
  -- Cancel: nothing sent, nothing recorded.
  wait_ready(C)
  inbox._view.sel = C
  inbox._render_view()
  local n_entries = #entries()
  answer('Cancel')
  key('1')
  vim.wait(300)
  eq(total_inputs(), 20, 'cancel sends nothing')
  eq(#entries(), n_entries, 'cancel records nothing')
  answer(ESC)
  key('1')
  vim.wait(300)
  eq(total_inputs(), 20, 'escape sends nothing')
  eq(#entries(), n_entries, 'escape records nothing')
  check(not UI.unexpected, 'no unexpected dialog: ' .. tostring(UI.unexpected))
end)

---------------------------------------------------------------------------
-- I4: the fresh checks
---------------------------------------------------------------------------

local function newest()
  return entries()[1]
end

test('I4: changes between opening and confirming refuse the send, with a notice and a record', function()
  setup()
  open_inbox(C)
  local cases = {
    { 'unblocked', function() set_agent(C, { status = 'idle', event = false }) end, 'not_blocked', 'is no longer waiting' },
    { 'seq bumped', function() set_agent(C, { bump = true, event = false }) end, 'not_blocked', 'is no longer waiting' },
    { 'terminal replaced', function() F.find_pane(C).terminal_id = 'term-new' end, 'replaced', 'was replaced' },
    { 'another question', function() F.set_screen(C, 'visible', CLAUDE_MULTI) end, 'question_changed', 'the question changed' },
    { 'pane closed', function()
      F.snapshot.panes = vim.tbl_filter(function(p) return p.pane_id ~= C end, F.snapshot.panes)
      F.snapshot.agents = vim.tbl_filter(function(a) return a.pane_id ~= C end, F.snapshot.agents)
    end, 'ended', 'has ended' },
    { 'Herdr stopped', function() F.stop() end, 'herdr_unavailable', 'Herdr is not available' },
  }
  local base = vim.deepcopy(F.snapshot)
  for i, case in ipairs(cases) do
    local name, mutate, reason, note = case[1], case[2], case[3], case[4]
    -- Start each case from the blocked agent, on a new episode.
    if i > 1 then
      F.stop()
      F.start()
      base.agents[1].state_change_seq = base.agents[1].state_change_seq + 10
      F.set_snapshot(vim.deepcopy(base))
      F.set_screen(C, 'visible', CLAUDE_PERM)
      F.emit('pane.agent_status_changed', { pane_id = C })
      herdr.resync()
    end
    wait_until(function()
      local it = ready(C)
      return it and it.seq == base.agents[1].state_change_seq
        and inbox.question_start(it) == 'Bash command · git push origin 006-inbox · Push the branch · Do you want to proceed?'
    end, 6000, 'baseline for ' .. name)
    inbox._view.sel = C
    NOTES = {}
    local before = #entries()
    local outcome
    answer(function()
      mutate()
      return 'Send'
    end)
    inbox.answer_choice(1, function(o)
      outcome = o
    end)
    wait_until(function()
      return outcome
    end, 5000, 'outcome for ' .. name)
    eq(outcome, 'refused:' .. reason, name)
    eq(total_inputs(), 0, name .. ': nothing sent')
    check(noted(note), name .. ': notice "' .. note .. '"; got ' .. vim.inspect(NOTES))
    eq(#entries(), before + 1, name .. ': one record')
    eq(newest().head.type, 'refused', name .. ': refused record')
    eq(newest().head.reason, reason, name .. ': reason')
  end
  -- A spinner-only change still sends.
  F.stop()
  F.start()
  base.agents[1].state_change_seq = base.agents[1].state_change_seq + 10
  F.set_snapshot(vim.deepcopy(base))
  F.set_screen(C, 'visible', CLAUDE_PERM)
  herdr.resync()
  wait_until(function()
    local it = ready(C)
    return it and it.seq == base.agents[1].state_change_seq
  end, 6000, 'baseline for the spinner case')
  inbox._view.sel = C
  local outcome
  answer(function()
    F.set_screen(C, 'visible', (CLAUDE_PERM:gsub('Thinking… %(3s%)', 'Thinking… (4s)')))
    return 'Send'
  end)
  inbox.answer_choice(1, function(o)
    outcome = o
  end)
  wait_until(function()
    return outcome
  end, 5000, 'spinner outcome')
  eq(outcome, 'sent', 'a spinner-only change does not count as another question')
  eq(inputs(C), { { keys = { '1' } } }, 'sent once')
  -- One action at a time (Review 1 B1). A 005 feature action holds the
  -- token: the answer is refused before any record, and nothing is sent.
  local it = reblock(C, function(i) return i.parse.understood end)
  inbox._view.sel = C
  local feature_token = herdr.begin_action('start')
  check(feature_token, 'a feature action runs')
  local entries_before = #entries()
  NOTES = {}
  outcome = nil
  answer('Send')
  inbox.answer_choice(1, function(o)
    outcome = o
  end)
  wait_until(function()
    return outcome
  end, 5000, 'outcome while a feature action runs')
  eq(outcome, 'busy', 'refused while a feature action runs')
  check(noted('a feature action is running'), 'notice: ' .. vim.inspect(NOTES))
  eq(#inputs(C), 1, 'nothing sent while a feature action runs')
  eq(#entries(), entries_before, 'nothing recorded while a feature action runs')
  herdr.end_action(feature_token)
  -- The other way: while an answer is being sent, a feature action cannot
  -- take the token, so every step of the answer is delivered.
  local taken
  F.on_input(C, function()
    if taken == nil then
      taken = herdr.begin_action('start') or false
    end
  end)
  check(item(C) and item(C).key == it.key, 'same episode')
  outcome = nil
  answer('Send')
  inbox.answer_choice(1, function(o)
    outcome = o
  end)
  wait_until(function()
    return outcome
  end, 5000, 'outcome of the answer')
  eq(outcome, 'sent', 'the answer completes')
  eq(taken, false, 'a feature action cannot start while an answer is sent')
  check(not herdr.action_running(), 'the token is released afterwards')
  -- Closing cancels in-flight requests, which never call back: the token
  -- must not stay held (Review 2 R-L1).
  check(herdr.begin_action('start'), 'an action starts')
  herdr.stop()
  check(not herdr.action_running(), 'stopping releases the token')
end)

---------------------------------------------------------------------------
-- I5: the delivery watch
---------------------------------------------------------------------------

test('I5: not taken gives not_confirmed and a notice, never a resend; taken gives confirmed', function()
  setup({ inbox = { confirm_ms = 300 } })
  open_inbox(C)
  answer('Send')
  key('1')
  wait_until(function()
    return newest() and newest().outcome_text == 'not confirmed'
  end, 3000, 'not_confirmed after 300 ms')
  check(noted('claude may not have taken the answer — press f to open its pane.'), 'notice')
  check(item(C) and item(C).notice:find('may not have taken', 1, true), 'item kept, with the notice')
  check(view_has('Notice: claude may not have taken the answer'), 'notice in the view')
  vim.wait(500)
  eq(#inputs(C), 1, 'no resend')
  -- An agent that takes the answer.
  F.on_input(L, function()
    set_agent(L, { status = 'working' })
  end)
  inbox._view.sel = L
  answer('Send')
  key('1')
  wait_until(function()
    for _, e in ipairs(entries()) do
      if e.head.agent.pane_id == L and e.outcome_text == 'confirmed' then
        return true
      end
    end
  end, 3000, 'confirmed')
  wait_until(function()
    return item(L) == nil
  end, 2000, 'item gone')
end)

---------------------------------------------------------------------------
-- I6: generic fallback and unsafe adapters
---------------------------------------------------------------------------

package.preload['sftest.raiser'] = function()
  return { name = 'raiser', read = function() error('boom') end, deliver = function() error('boom') end }
end
local BAD = { mode = 'newline' }
package.preload['sftest.bad'] = function()
  return {
    name = 'bad',
    read = function()
      return { understood = true, question = 'Pick one', choices = { { label = 'one', id = '1' } }, free_text = false }
    end,
    deliver = function()
      if BAD.mode == 'newline' then
        return { { text = 'rm -rf x\n' } }
      elseif BAD.mode == 'key' then
        return { { keys = { 'F13' } } }
      elseif BAD.mode == 'c1' then
        return { { text = 'ok\194\155[2J' } }
      elseif BAD.mode == 'empty' then
        return { { keys = {} } }
      end
      return { { keys = { '1' } }, { keys = { '1' } }, { keys = { '1' } }, { keys = { '1' } }, { keys = { '1' } } }
    end,
  }
end

test('I6: no adapter, a preset turned off, an unread screen and a raising adapter fall back; unsafe steps refused',
  function()
    setup({ inbox = { adapters = { claude = false, codex = 'sftest.raiser' } }, nowait = true })
    F.set_screen(L, 'visible', 'compiling…\n⠋ building')
    -- Re-read the line pane with the screen it does not understand.
    set_agent(L, { bump = true })
    wait_until(function()
      return item(C) and item(C).parse and item(L) and item(L).parse and not item(L).parse.understood
        and item(G) and item(G).parse
    end, 3000, 'items parsed')
    open_inbox(C)
    check(view_has('adapter: generic') and view_has('(question could not be read — press f to answer in the pane)'),
      'claude turned off: generic')
    check(vim.tbl_contains(vim.split(view_text(), '\n'), '[s] skip  [f] pane'), 'only skip and open the pane\n' .. view_text()) -- 019: the item's key line
    for _, id in ipairs({ C, L, G }) do
      inbox._view.sel = id
      inbox._render_view()
      key('1')
      key('t')
    end
    check(view_has('generic (adapter raiser failed)'), 'raising adapter named')
    eq(total_inputs(), 0, 'nothing sent')
    eq(#UI.prompts, 0, 'no confirmation offered')
    eq(#entries(), 0, 'nothing recorded')
    -- Unsafe steps.
    vim.g.specforge = { inbox = { adapters = { fakeagent = 'line', claude = 'sftest.bad' } } }
    for _, mode in ipairs({ 'newline', 'key', 'five', 'c1', 'empty' }) do
      BAD.mode = mode
      reblock(C, function(it)
        return it.adapter.name == 'bad' and it.parse.understood
      end)
      inbox._view.sel = C
      local outcome
      answer('Send')
      inbox.answer_choice(1, function(o)
        outcome = o
      end)
      wait_until(function()
        return outcome
      end, 3000, 'outcome ' .. mode)
      eq(outcome, 'refused:unsafe_input', mode)
      eq(newest().head.reason, 'unsafe_input', mode .. ' recorded')
      eq(total_inputs(), 0, mode .. ': nothing sent')
    end
  end)

---------------------------------------------------------------------------
-- I7: skip and open the pane
---------------------------------------------------------------------------

test('I7: s moves an item last until its question changes; f only focuses', function()
  setup()
  F.snapshot.panes = vim.tbl_filter(function(p) return p.pane_id ~= G end, F.snapshot.panes)
  F.snapshot.agents = vim.tbl_filter(function(a) return a.pane_id ~= G end, F.snapshot.agents)
  F.emit('pane.closed', { pane_id = G })
  wait_until(function()
    return #inbox.items() == 2
  end, 2000, 'two items')
  open_inbox()
  local first = inbox.items()[1].pane_id
  local second = inbox.items()[2].pane_id
  inbox._view.sel = first
  key('s')
  eq(inbox.items()[2].pane_id, first, 'skipped item last')
  wait_until(function()
    return has('  ~ ')
  end, 2000, 'marked ~ in the dashboard')
  eq(total_inputs(), 0, 'skip sends nothing')
  eq(#entries(), 0, 'skip records nothing')
  -- A new question with seq bumped.
  local re = reblock(first)
  check(not re.skipped, 'new episode unskipped')
  -- A follow-up question with the same seq and no Herdr event.
  inbox._view.sel = first
  key('s')
  check(item(first).skipped, 'skipped again')
  local n_events = F.count('session.snapshot')
  F.set_screen(first, 'visible', first == C and CLAUDE_MULTI or 'Another thing?\n> ')
  wait_until(function()
    return not item(first).skipped
  end, 2000, 'follow-up question unskipped within 2 s without an event')
  check(F.count('session.snapshot') == n_events, 'no snapshot was needed')
  -- f on the second item.
  inbox._view.sel = second
  local focused
  inbox.focus_selected(function(ok)
    focused = ok
  end)
  wait_until(function()
    return focused ~= nil
  end, 2000, 'focus done')
  check(focused, 'focused')
  local focus = vim.tbl_filter(function(r) return r.method == 'pane.focus' end, F.requests)
  eq(#focus, 1, 'one pane.focus')
  eq(focus[1].params.pane_id, second, 'on the second item')
  eq(total_inputs(), 0, 'f sends no input')
end)

---------------------------------------------------------------------------
-- I8: the audit trail
---------------------------------------------------------------------------

local GHP = 'ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789ab'
local SK = 'sk-' .. string.rep('a1B2', 10)
local PEM_BODY = 'MIIEowIBAAKCAQEAabcdef'

test('I8: one entry per answer with every field; secrets and escapes never stored; cut at 500; filters', function()
  setup()
  F.set_screen(L, 'visible', 'Use ' .. GHP .. ' with api_key=hunter2hunter2 \27[31mnow\27[0m,'
    .. ' Authorization: Bearer zq81LKmw2x, https://u:pw9secret@host? [y/n]\n>')
  reblock(L, function(it)
    return inbox.question_start(it):find('Use ', 1, true)
  end)
  open_inbox(L)
  answer('Send')
  key('1')
  wait_until(function()
    return #inputs(L) == 1
  end, 3000, 'sent')
  -- A PEM block, refused (the agent moves on at confirmation).
  F.set_screen(L, 'visible', '-----BEGIN RSA PRIVATE KEY-----\n' .. PEM_BODY .. '\n-----END RSA PRIVATE KEY-----\n>')
  reblock(L, function(it)
    return inbox.question_start(it):find('BEGIN', 1, true)
  end)
  inbox._view.sel = L
  answer('typed ' .. SK, function()
    set_agent(L, { bump = true, event = false })
    return 'Send'
  end)
  key('t')
  wait_until(function()
    return #entries() == 2
  end, 3000, 'refusal recorded')
  -- A 700-character question.
  local long = 'Q' .. string.rep('long ', 140) .. '? [y/n]'
  F.set_screen(L, 'visible', long .. '\n>')
  reblock(L, function(it)
    return inbox.question_start(it):sub(1, 5) == 'Qlong'
  end)
  inbox._view.sel = L
  answer('Send')
  key('2')
  wait_until(function()
    return #inputs(L) == 2 and not inbox._state.sending
  end, 3000, 'long answer sent')
  -- The claude agent, for the second project file.
  inbox._view.sel = C
  answer('Send')
  key('1')
  wait_until(function()
    return #inputs(C) == 1 and #entries() == 4
  end, 3000, 'claude answer sent')
  -- Entries and fields.
  local all = entries()
  eq(#all, 4, 'one entry per sent or refused answer')
  local dir = audit.dir()
  for name in vim.fs.dir(dir) do
    for line in io.lines(dir .. '/' .. name) do
      local rec = vim.json.decode(line)
      if rec.type == 'authorized' or rec.type == 'refused' then
        for _, f in ipairs({ 'v', 'id', 'time', 'type', 'project', 'feature', 'agent', 'question', 'choices',
          'shortened', 'answer', 'authorized_by', 'via', 'adapter' }) do
          check(rec[f] ~= nil, 'field ' .. f .. ' in ' .. line)
        end
        for _, f in ipairs({ 'name', 'kind', 'pane_id', 'terminal_id', 'session', 'seq' }) do
          check(rec.agent[f] ~= nil, 'agent.' .. f)
        end
        check(rec.answer.kind and rec.answer.value, 'answer kind and value')
        eq({ rec.authorized_by, rec.via }, { 'developer', 'inbox' }, 'authorized by the developer in the inbox')
      end
    end
    local st = uv.fs_stat(dir .. '/' .. name)
    eq(bit.band(st.mode, 511), 384, name .. ' has mode 0600')
  end
  eq(bit.band(uv.fs_stat(dir).mode, 511), 448, 'audit folder has mode 0700')
  -- Masking.
  local bytes = stored_bytes()
  for _, secret in ipairs({ GHP, 'hunter2hunter2', PEM_BODY, SK, '\27', '[31m', 'zq81LKmw2x', 'pw9secret' }) do
    check(not bytes:find(secret, 1, true), 'not stored: ' .. vim.inspect(secret))
  end
  check(bytes:find('[masked]', 1, true), 'masked marker present')
  -- The 500-character cut.
  local cut
  for _, e in ipairs(all) do
    if e.head.question:sub(1, 5) == 'Qlong' then
      cut = e.head
    end
  end
  check(cut, 'long entry found')
  local total = vim.fn.strchars(cut.question)
  for _, c in ipairs(cut.choices) do
    total = total + vim.fn.strchars(c.label)
  end
  check(total <= 500, 'at most 500 characters: ' .. total)
  eq(cut.shortened, true, 'shortened')
  eq(cut.answer, { kind = 'choice', id = 'n', value = 'no' }, 'choice answer recorded')
  -- Outcome texts.
  local outcomes = vim.tbl_map(function(e) return e.outcome_text end, all)
  check(vim.tbl_contains(outcomes, 'refused: not_blocked'), 'refusal shown')
  -- The view: by project, by feature, unreadable lines.
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  goto_row('p:' .. A)
  press('L')
  local av = audit._view
  local function audit_text()
    return table.concat(vim.api.nvim_buf_get_lines(av.buf, 0, -1, false), '\n')
  end
  check(audit_text():find('filter: ' .. vim.fs.basename(A), 1, true), 'project filter')
  check(audit_text():find('claude', 1, true) and not audit_text():find('fakeagent', 1, true), 'only alpha rows')
  check(vim.fn.bufwinid(S.buf) ~= -1, 'dashboard still shown')
  S.expanded['p:' .. B] = true
  dashboard._render()
  goto_row('f:' .. B .. SEP .. '003-a')
  press('L')
  check(audit_text():find('filter: ' .. vim.fs.basename(B) .. ' / 003-a', 1, true), 'feature filter')
  check(audit_text():find('fakeagent', 1, true) and not audit_text():find('claude  "', 1, true), 'only 003-a rows')
  check(audit_text():find('refused: not_blocked', 1, true), 'refusal row')
  local f = assert(io.open(audit.file_for(B), 'a'))
  f:write('not json\n')
  f:close()
  vim.api.nvim_set_current_win(vim.fn.bufwinid(av.buf))
  press('a')
  check(audit_text():find('filter: all  · unreadable lines: 1', 1, true), 'unreadable line counted')
  local rows = vim.tbl_count(av.rows) -- 019: separators between projects are not rows
  eq(rows, 4, 'four rows when unfiltered')
  -- An audit folder that cannot be written: nothing is sent.
  reblock(C)
  -- The folder 0500 stops a new file; the project's existing file 0400
  -- stops an append to it.
  uv.fs_chmod(dir, 320) -- 0500
  uv.fs_chmod(audit.file_for(A), 256) -- 0400
  local sent_before = total_inputs()
  inbox._view.sel = C
  NOTES = {}
  local outcome
  answer('Send')
  inbox.answer_choice(1, function(o)
    outcome = o
  end)
  wait_until(function()
    return outcome
  end, 3000, 'unwritable outcome')
  uv.fs_chmod(dir, 448)
  uv.fs_chmod(audit.file_for(A), 384)
  eq(outcome, 'not_written', 'not written')
  eq(total_inputs(), sent_before, 'nothing sent when the audit trail cannot be written')
  check(noted('Not sent: could not write the audit trail ('), 'notice names the audit trail')
end)

---------------------------------------------------------------------------
-- I9: Herdr not running
---------------------------------------------------------------------------

test('I9: without Herdr the inbox says why, the dashboard works and the audit view opens', function()
  vim.g.specforge = nil
  register(A)
  open_dashboard()
  wait_until(function()
    return has('Herdr: unavailable')
  end, 3000, 'Herdr unavailable')
  check(not has('Inbox ('), 'no inbox section')
  check(has(vim.fs.basename(A)), 'projects still listed')
  open_inbox()
  check(view_has('Herdr: unavailable — Herdr is not running'), "004's reason in the inbox view")
  check(view_has('The audit trail (L) stays available.'), 'audit still reachable')
  key('L')
  check(audit._view.buf and vim.api.nvim_buf_is_valid(audit._view.buf), 'audit view opens')
  -- Closing the dashboard closes both views.
  dashboard.close()
  check(not (inbox._view.buf and vim.api.nvim_buf_is_valid(inbox._view.buf)), 'inbox view closed')
  check(not (audit._view.buf and vim.api.nvim_buf_is_valid(audit._view.buf)), 'audit view closed')
end)

---------------------------------------------------------------------------
-- Feature 008: styles in the inbox view and the dashboard's Inbox (U3)
---------------------------------------------------------------------------

local ui = require('specforge.ui')

--- The style marks of buf, by 0-based line: { group, col, end_col, whole }.
local function marks_of(buf)
  local out = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ui.NS, 0, -1, { details = true })) do
    local d = m[4]
    out[m[2]] = out[m[2]] or {}
    table.insert(out[m[2]], { group = d.line_hl_group or d.hl_group, col = m[3], end_col = d.end_col,
      whole = d.line_hl_group ~= nil })
  end
  return out
end

local function groups_on(marks, l)
  local g = {}
  for _, m in ipairs(marks[l] or {}) do
    g[#g + 1] = m.group
  end
  return g
end

test('U3: the question is a band, agent text is soft, SpecForge text is plain; by position only', function()
  setup()
  -- A long command wraps; agent text imitates SpecForge's key line.
  local long = ' rm ' .. string.rep('scratch-file ', 30)
  local screen = CLAUDE_PERM2:gsub(' rm scratch%.txt', long)
  F.set_screen(C, 'visible', context(20) .. '\nKeys: x pretend\n' .. screen)
  reblock(C)
  open_inbox(C)
  wait_until(function()
    return view_has('Agent output') and view_has('Keys: x pretend')
  end, 3000, 'context read\n' .. view_text())
  local buf = inbox._view.buf
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local marks = marks_of(buf)
  local qhead, choices, keys
  for i, l in ipairs(lines) do
    if l:find('^Question %(reported by the agent') then
      qhead = i - 1
    elseif l == 'Choices' then
      choices = i - 1
    elseif l:find('^%[1%-') then -- 019: the key line from ui.keys
      keys = i - 1
    end
  end
  check(qhead and choices and keys, 'layout found\n' .. view_text())
  check(choices - qhead > 3, 'the question wraps over several lines\n' .. view_text())
  for l = qhead + 1, choices - 1 do
    eq(groups_on(marks, l), { 'SpecForgeQuestion' }, 'question line ' .. l .. ' is a band')
    local whole = false
    for _, m in ipairs(marks[l]) do
      whole = whole or m.whole
    end
    check(whole, 'whole line')
  end
  for _, l in ipairs({ 0, qhead, choices }) do
    eq(groups_on(marks, l), {}, 'SpecForge line ' .. l .. ' plain: ' .. lines[l + 1])
  end
  -- 019 (FR-015): key lines carry only the key and action styles.
  for _, l in ipairs({ 1, keys }) do
    for _, g in ipairs(groups_on(marks, l)) do
      check(g == 'SpecForgeKey' or g == 'SpecForgeKeyAction', 'key line ' .. l .. ': ' .. g)
    end
  end
  for l = choices + 1, keys - 2 do -- 019: an empty line before the key line
    eq(groups_on(marks, l), { 'SpecForgeAgentText' }, 'choice ' .. lines[l + 1])
    eq(marks[l][1].col, #'  1  ', 'the choice text, not its number')
  end
  local saw_fake_keys = false
  for i, l in ipairs(lines) do
    if l:find('Agent output', 1, true) then
      for _, g in ipairs(groups_on(marks, i - 1)) do -- 019: a separator
        check(g == 'SpecForgeSection' or g == 'SpecForgeRule', 'the Agent output separator: ' .. g)
      end
    elseif l:find('ctx line') or l:find('Keys: x pretend', 1, true) then
      eq(groups_on(marks, i - 1), { 'SpecForgeAgentText' }, 'context ' .. l)
      saw_fake_keys = saw_fake_keys or l:find('Keys: x', 1, true) ~= nil
    elseif l:find('^[> ] [!?~] ') then
      eq(groups_on(marks, i - 1), { 'SpecForgeAgentBlocked' }, 'list mark ' .. l)
      eq({ marks[i - 1][1].col, marks[i - 1][1].end_col }, { 2, 3 }, 'only the mark')
    end
  end
  check(saw_fake_keys, 'agent text that looks like a key line is styled as agent text')
  -- The dashboard's Inbox section: the mark and the question excerpt only.
  local dl = vim.api.nvim_buf_get_lines(S.buf, 0, -1, false)
  local dm = marks_of(S.buf)
  local n = 0
  for _, it in ipairs(inbox.items()) do
    local t, qcol, qend = inbox.line_for(it)
    for i, l in ipairs(dl) do
      if l:sub(1, 2 + qcol) == ('  ' .. t):sub(1, 2 + qcol)
        and l:find('^  ! ') and dm[i - 1] then
        local got = {}
        for _, m in ipairs(dm[i - 1]) do
          if m.group then -- 019: the bar ▌ is virtual text, without a group
            got[m.group] = { m.col, m.end_col }
          end
        end
        -- 019 (FR-003): the excerpt line is a band (line highlight).
        if got.SpecForgeQuestion and got.SpecForgeQuestion[1] == 0 then
          n = n + 1
          eq(got.SpecForgeAgentBlocked, { 2, 3 }, 'dashboard mark styled')
          local _ = qend
          check(vim.tbl_count(got) == 2, 'nothing else styled: ' .. l)
        end
      end
    end
  end
  check(n >= 2, 'dashboard inbox lines found\n' .. table.concat(dl, '\n'))
  -- Review 1 S2: SpecForge's own placeholders never take the question style.
  local now = vim.uv.now()
  for _, it in ipairs({
    { type = 'blocked', agent_name = 'claude', feature = 'x', first_seen = now },
    { type = 'blocked', agent_name = 'claude', feature = 'x', first_seen = now, parse = { understood = false } },
    { type = 'waiting', agent_name = 'claude', feature = 'x', first_seen = now, wparse = { question = '' } },
  }) do
    local t, qcol = inbox.line_for(it)
    check(t:find('%(.*%)$') and qcol == nil, 'placeholder not styled: ' .. t)
  end
  local t, qcol = inbox.line_for({ type = 'blocked', agent_name = 'claude', feature = 'x', first_seen = now,
    parse = { understood = false }, blocked_label = 'Pick a model' })
  check(qcol ~= nil, "the agent's own label is still styled: " .. t)
end)

T.report()
