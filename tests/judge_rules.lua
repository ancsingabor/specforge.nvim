-- Headless acceptance runner for Feature 018 (Judge and Rules Correctness).
--   nvim --headless --clean -l tests/judge_rules.lua
-- Cases J1–J16 of specs/018-judge-and-rules-correctness/quickstart.md.
-- Uses isolated editor state (HOME and every XDG_* folder point at a
-- temporary folder, where the rules files and the audit trail live too),
-- scratch git checkouts, synthetic screens, the scripted fake Herdr server of
-- tests/support.lua and tests/fixtures/fake_judge.lua. The real Herdr, real
-- model providers and the maintainer's state are never reached. Exits
-- nonzero on any failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfj-XXXXXX')))
-- Isolation (constitution V), before any SpecForge module loads.
vim.env.HOME = TMP .. '/home'
vim.fn.mkdir(vim.env.HOME, 'p')
vim.env.HERDR_SOCKET_PATH = TMP .. '/herdr.sock'
vim.env.HERDR_PANE_ID = nil
vim.env.XDG_STATE_HOME = TMP .. '/state'
vim.env.XDG_CONFIG_HOME = TMP .. '/config'
vim.env.XDG_DATA_HOME = TMP .. '/data'
vim.env.XDG_CACHE_HOME = TMP .. '/cache'
vim.opt.runtimepath:prepend(ROOT)
package.path = ROOT .. '/?.lua;' .. package.path -- tests.fixtures.fake_judge
vim.g.specforge = { watch = false }
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.columns, vim.o.lines = 240, 80

local T = dofile(ROOT .. '/tests/support.lua')
local herdr = require('specforge.herdr')
local dashboard = require('specforge.dashboard')
local inbox = require('specforge.inbox')
local audit = require('specforge.audit')
local policy = require('specforge.policy')
local provider = require('specforge.provider')
local rules = require('specforge.rules')
local observer = require('specforge.observer')
local registry = require('specforge.registry')
local FJ = require('tests.fixtures.fake_judge')
local S = T.S
local check, eq, wait_until = T.check, T.eq, T.wait_until
local fake_herdr, make_checkout, register, write = T.fake_herdr, T.make_checkout, T.register, T.write
local pane, snapshot, press = T.pane, T.snapshot, T.press

---------------------------------------------------------------------------
-- Scripted dialogs, notices and echoes (as in tests/waiting.lua)
---------------------------------------------------------------------------

local ESC = {}
local DEF = {} -- take the prefilled value of an input
local UI = { queue = {}, prompts = {} }

local function answer(...)
  for _, a in ipairs({ ... }) do
    UI.queue[#UI.queue + 1] = a
  end
end

local function next_answer(kind, opts, items)
  UI.prompts[#UI.prompts + 1] = { kind = kind, prompt = opts.prompt, items = items, default = opts.default }
  local a = table.remove(UI.queue, 1)
  if type(a) == 'function' then
    a = a() -- runs while the dialog is open (between opening and confirming)
  end
  if a == DEF then
    a = opts.default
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

local ECHO = {}
vim.api.nvim_echo = function(chunks)
  for _, c in ipairs(chunks) do
    ECHO[#ECHO + 1] = c[1]
  end
end

local function noted(s)
  local n = 0
  for _, x in ipairs(NOTES) do
    if x:find(s, 1, true) then
      n = n + 1
    end
  end
  return n
end

local function echoed()
  return table.concat(ECHO, '')
end

local function prompts_of(kind)
  local out = {}
  for _, p in ipairs(UI.prompts) do
    if p.kind == kind then
      out[#out + 1] = p
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Fixture: Spec Kit repositories with every task state (synthetic)
---------------------------------------------------------------------------

local function tasks_file(n_done, n_open, first_open)
  local out = { '# Tasks', '' }
  for i = 1, n_done + n_open do
    local open = i > n_done
    local text = (open and i == n_done + 1 and first_open) or ('Task ' .. i)
    out[#out + 1] = string.format('- [%s] T%03d %s', open and ' ' or 'x', i, text)
  end
  return table.concat(out, '\n') .. '\n'
end

--- A registered Spec Kit repository with features 001-done (8/8), 002-progress
--- (3/8, next T004 Add the counter), 003-notasks (spec and plan only) and
--- 004-empty (a tasks.md with no task line).
local function make_proj(name)
  local dir = make_checkout(name, { features = { '001-done', '002-progress', '003-notasks', '004-empty' } })
  for _, f in ipairs({ '001-done', '002-progress', '003-notasks', '004-empty' }) do
    write(dir .. '/specs/' .. f .. '/plan.md', '# Plan\n')
  end
  write(dir .. '/specs/001-done/tasks.md', tasks_file(8, 0))
  write(dir .. '/specs/002-progress/tasks.md', tasks_file(3, 5, 'Add the counter'))
  write(dir .. '/specs/004-empty/tasks.md', '# Tasks\n\nNothing planned yet.\n')
  return dir
end

local FAKE = 'tests.fixtures.fake_judge'
local PROJ, PROJ2, KEY, KEY2, OUTSIDE
local F -- the current fake server

--- The judge on for `path` in `mode` (projects keep their other settings).
local function judge_on(path, mode, judge, globals)
  local g = vim.deepcopy(vim.g.specforge)
  g.judge = type(g.judge) == 'table' and g.judge or {}
  g.judge.projects = g.judge.projects or {}
  g.judge.projects[path] = { mode = mode, judge = judge or FAKE }
  for k, v in pairs(globals or {}) do
    g.judge[k] = v
  end
  vim.g.specforge = g
end

local Q_WORK = '✻ Working… (3s · esc to interrupt)\n'

local function screen(question, tag)
  return 'build output ' .. (tag or '') .. '\nmore output\n\n' .. question .. '\n> '
end

--- Panes: w1–w4 on proj's 001–004, w5 another on proj 002, w6 on proj2 002,
--- w7 outside every project, w8 a claude agent on proj 002, w9 on proj 003.
local P = { 'w1:p1', 'w2:p1', 'w3:p1', 'w4:p1', 'w5:p1', 'w6:p1', 'w7:p1', 'w8:p1', 'w9:p1' }

local function snap(panes)
  local s = snapshot(panes)
  for _, a in ipairs(s.agents) do
    a.state_change_seq = 1
    a.completion_seq = vim.NIL
  end
  return s
end

local function setup(opts)
  opts = opts or {}
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  NOTES, ECHO = {}, {}
  FJ.reset()
  policy._reset()
  PROJ, PROJ2 = make_proj('proj'), make_proj('proj2')
  KEY, KEY2 = rules.key_for(PROJ), rules.key_for(PROJ2)
  OUTSIDE = TMP .. '/outside-' .. tostring(uv.hrtime())
  vim.fn.mkdir(OUTSIDE, 'p')
  OUTSIDE = uv.fs_realpath(OUTSIDE)
  vim.g.specforge = { watch = false, inbox = { confirm_ms = 2000 } }
  register(PROJ)
  register(PROJ2)
  local panes = {
    pane(P[1], 'w1', { agent = 'codex', cwd = PROJ, token = '001-done' }),
    pane(P[2], 'w2', { agent = 'codex', cwd = PROJ, token = '002-progress' }),
    pane(P[3], 'w3', { agent = 'codex', cwd = PROJ, token = '003-notasks' }),
    pane(P[4], 'w4', { agent = 'codex', cwd = PROJ, token = '004-empty' }),
    pane(P[5], 'w5', { agent = 'codex', cwd = PROJ, token = '002-progress' }),
    pane(P[6], 'w6', { agent = 'codex', cwd = PROJ2, token = '002-progress' }),
    pane(P[7], 'w7', { agent = 'codex', cwd = OUTSIDE }),
    pane(P[8], 'w8', { agent = 'claude', cwd = PROJ, token = '002-progress' }),
    pane(P[9], 'w9', { agent = 'codex', cwd = PROJ, token = '003-notasks' }),
  }
  local screens = {}
  for _, id in ipairs(P) do
    screens[id] = { visible = Q_WORK }
  end
  F = fake_herdr({ snapshot = snap(panes), screens = screens })
  F.start()
  T.open_dashboard()
  wait_until(function()
    return herdr.status() == 'live' and S.agents ~= nil
  end, 4000, 'dashboard live')
end

local function waiting(id)
  local it = inbox.item_for(id)
  return it and it.type == 'waiting' and it or nil
end

--- The agent finishes a turn whose screen is `text` and its item appears.
local function finish_screen(id, text)
  local before = waiting(id)
  F.finish(id, 'idle', text)
  local want = F.agent_of(id).completion_seq
  wait_until(function()
    local it = waiting(id)
    return it and it ~= before and it.completion == want
  end, 4000, 'new waiting item of ' .. id)
  return waiting(id)
end

local function finish(id, question, tag)
  return finish_screen(id, screen(question, tag))
end

--- The item's decision, once the judge is done with it.
local function decided(id)
  wait_until(function()
    local it = waiting(id)
    return it and type(it.decision) == 'table' and not it.rejudging
  end, 4000, 'judge decision for ' .. id)
  return waiting(id).decision
end

local function work(id)
  F.work(id)
  wait_until(function()
    return waiting(id) == nil
  end, 4000, id .. ' working')
end

local function inputs(id)
  return F.inputs[id] or {}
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

--- Decision records of one turn of a pane.
local function decisions_of(id, completion)
  local out = {}
  for _, r in ipairs(records({ type = 'decision' })) do
    if r.agent.pane_id == id and r.agent.completion == completion then
      out[#out + 1] = r
    end
  end
  return out
end

--- Judge calls whose screen holds `tag`.
local function calls_with(tag)
  local n = 0
  for _, c in ipairs(FJ.calls) do
    n = n + (table.concat(c.screen or {}, '\n'):find(tag, 1, true) and 1 or 0)
  end
  return n
end

local function details(it)
  return table.concat(policy.lines(it), '\n')
end

local function select(id)
  inbox._view.sel = id
end

--- m on the waiting item of pane `id`; returns a function giving the outcome.
local function learn(id)
  select(id)
  local out = { done = false }
  inbox.learn_selected(function(o)
    out.done, out.value = true, o
  end)
  return out
end

local function wait_done(out, msg)
  wait_until(function()
    return out.done
  end, 4000, msg or 'flow done')
  return out.value
end

local function read_file(path)
  local f = io.open(path, 'rb')
  if not f then
    return nil
  end
  local s = f:read('*a')
  f:close()
  return s
end

local CASES = {}
local function case(name, fn)
  CASES[#CASES + 1] = { name, fn }
end

-- cases

---------------------------------------------------------------------------
-- US1: task facts (J1–J3)
---------------------------------------------------------------------------

case('J1: the facts line and the judge input tell the task states apart', function()
  setup()
  judge_on(PROJ, 'show')
  local cases = {
    { P[1], 'J1-001', 'all 8 done (8/8)' },
    { P[2], 'J1-002', '3/8 done' },
    { P[3], 'J1-003', 'no tasks.md yet' },
    { P[4], 'J1-004', 'tasks.md has no tasks' },
  }
  for _, c in ipairs(cases) do
    finish(c[1], 'Shall I continue?', c[2])
  end
  local texts = {}
  for _, c in ipairs(cases) do
    decided(c[1])
    local d = details(waiting(c[1]))
    check(d:find(c[3], 1, true) ~= nil, c[2] .. ' facts line has ' .. c[3] .. '\n' .. d)
    check(not d:find('could not be read', 1, true), c[2] .. ' readable')
    for _, call in ipairs(FJ.calls) do
      if table.concat(call.screen, '\n'):find(c[2], 1, true) then
        eq(call.facts.tasks, c[3], c[2] .. ' judge input tasks')
      end
    end
    texts[#texts + 1] = c[3]
  end
  check(details(waiting(P[2])):find('tasks 3/8 done · next task T004 Add the counter', 1, true) ~= nil,
    'progress names the next task\n' .. details(waiting(P[2])))
  check(details(waiting(P[1])):find('facts: phase Task list present · tasks all 8 done (8/8)', 1, true) ~= nil,
    'done line')
  -- A branch whose feature folder does not exist yet (no specs/005-new/):
  -- a fact, not an error (D2). Placement needs a folder, so the facts are
  -- read directly, as judge_turn does.
  local facts
  observer.feature_facts(PROJ, '005-new', function(f)
    facts = f
  end)
  wait_until(function()
    return facts ~= nil
  end, 2000, 'facts of 005-new')
  eq(facts.tasks, { state = 'no_folder' }, 'no folder yet')
  eq(policy._facts_line(facts), 'facts: no feature folder yet', 'its facts line')
  local input = policy.build_input({ kind = 'codex', project = PROJ, main = PROJ }, { 'x?' }, nil, facts)
  eq(input.facts.tasks, 'no feature folder yet', 'its judge input')
  texts[#texts + 1] = input.facts.tasks
  local seen = {}
  for _, t in ipairs(texts) do
    check(not seen[t], 'pairwise different: ' .. t)
    seen[t] = true
  end
  -- No specs/ folder at all: the same fact.
  local bare = TMP .. '/bare-' .. tostring(uv.hrtime())
  vim.fn.mkdir(bare, 'p')
  facts = nil
  observer.feature_facts(uv.fs_realpath(bare), '001-x', function(f)
    facts = f
  end)
  wait_until(function()
    return facts ~= nil
  end, 2000, 'facts without specs/')
  eq(facts.tasks, { state = 'no_folder' }, 'no specs folder yet')
end)

case('J2: a broken link stays an error; a tasks.md not read is never "all done"', function()
  setup()
  local function facts_of(fid)
    local out, err
    observer.feature_facts(PROJ, fid, function(f, e)
      out, err = f or false, e
    end)
    wait_until(function()
      return out ~= nil
    end, 2000, 'facts of ' .. fid)
    return out or { feature = fid, workspace = PROJ, error = err }
  end
  vim.fn.delete(PROJ .. '/specs/002-progress', 'rf')
  assert(uv.fs_symlink(PROJ .. '/specs/gone-away', PROJ .. '/specs/002-progress'))
  local line = policy._facts_line(facts_of('002-progress'))
  check(line:find('could not be read (', 1, true) and line:find('broken link', 1, true), 'broken link: ' .. line)
  write(PROJ .. '/specs/001-done/tasks.md', tasks_file(8, 0) .. string.rep('x', 1048577))
  local f = facts_of('001-done')
  eq(f.tasks, { state = 'unreadable', reason = 'larger than 1 MiB' }, 'too large')
  eq(policy.tasks_text(f), 'tasks.md could not be read (larger than 1 MiB)', 'its text')
  check(not policy._facts_line(f):find('done', 1, true), 'not "all done": ' .. policy._facts_line(f))
  -- A plan rule there asks with the old, general reason.
  local d = policy.decide({ max_consecutive = 5 }, { status = 'ok', rule = 'S1' }, { { id = 'S1', enabled = true,
    plan = true } }, f, { auto_tasks = {}, auto_since_dev = 0 })
  eq(d.reason_code, 'plan_no_task', 'unreadable asks plan_no_task')
end)

case('J3: a plan rule on a feature with no tasks.md or with every task done asks, saying which', function()
  setup()
  judge_on(PROJ, 'show')
  FJ.script = {
    { match = 'J3', result = function(input)
      return { waiting = true, question = 'Shall I continue?', rule = 'S1', reason = 'fits S1' }
    end },
  }
  finish(P[3], 'Shall I continue?', 'J3-003')
  finish(P[1], 'Shall I continue?', 'J3-001')
  local d3, d1 = decided(P[3]), decided(P[1])
  eq({ d3.outcome, d3.reason_code }, { 'asked', 'plan_no_tasks_file' }, 'no tasks.md')
  eq({ d1.outcome, d1.reason_code }, { 'asked', 'plan_all_done' }, 'all done')
  eq(audit.reason_text(d3.reason_code), 'there is no tasks.md yet', 'its text')
  eq(audit.reason_text(d1.reason_code), 'every task in tasks.md is done', 'its text')
  check(details(waiting(P[1])):find('asks you — every task in tasks.md is done', 1, true) ~= nil, 'shown')
end)

---------------------------------------------------------------------------
-- US2: a saved rule deals with its item; rule changes re-judge (J4–J10)
---------------------------------------------------------------------------

local WORDS = { 'alpha', 'bravo', 'charlie', 'delta', 'echo', 'foxtrot', 'golf', 'hotel', 'india', 'juliet' }

case('J4: m, save, Send: one authorized record naming the rule, then one send (10 runs)', function()
  setup()
  judge_on(PROJ, 'show')
  for run = 1, 10 do
    local w = WORDS[run]
    local it = finish(P[2], 'Shall I go on with ' .. w .. '?', 'J4-' .. run)
    decided(P[2])
    local completion = it.completion
    local n_calls = #FJ.calls
    local reply = 'Go on, ' .. w .. '.'
    -- A kind of its own per run: the same kind would rightly warn (J15).
    answer('asks ' .. w, reply, 'No', 'This project', 'Send')
    local out = learn(P[2])
    eq(wait_done(out, 'run ' .. run), 'sent', 'run ' .. run .. ': sent')
    local q = prompts_of('select')[#prompts_of('select')]
    check(q.prompt:find("^Send '" .. vim.pesc(reply) .. "' to .+ now%?$") ~= nil, 'run ' .. run .. ': ' .. q.prompt)
    eq(q.items, { 'Not now', 'Send' }, 'run ' .. run .. ': Not now first')
    local rid = 'P' .. run
    local auth, sent
    for i, r in ipairs(records()) do
      if r.agent and r.agent.pane_id == P[2] and r.agent.completion == completion and r.type == 'authorized' then
        auth = auth and error('two authorized records') or { i = i, r = r }
      end
      if auth and r.type == 'sent' and r.id == auth.r.id then
        sent = i
      end
    end
    check(auth ~= nil and sent ~= nil and sent > auth.i, 'run ' .. run .. ': authorized before sent')
    eq(auth.r.authorized_by, 'developer', 'run ' .. run .. ': by the developer')
    eq(auth.r.rule, { list = KEY, id = rid }, 'run ' .. run .. ': the rule named')
    eq(inputs(P[2])[#inputs(P[2])], { text = reply, keys = { 'Enter' } }, 'run ' .. run .. ': the reply sent')
    eq(#inputs(P[2]), run, 'run ' .. run .. ': sent once')
    eq(#decisions_of(P[2], completion), 1, 'run ' .. run .. ': not judged again after the save')
    eq(#FJ.calls, n_calls, 'run ' .. run .. ': no judge call for the held item')
    work(P[2])
  end
  check(UI.unexpected == nil, 'no unexpected dialog: ' .. tostring(UI.unexpected))
end)

case('J5: Not now sends nothing in this turn; the next turn uses the new rule (10 runs)', function()
  setup()
  judge_on(PROJ, 'auto', FAKE, { max_consecutive = 20 })
  -- Name the project rule whose kind's word is on the screen.
  FJ.script = {
    { match = 'J5', result = function(input)
      local text = table.concat(input.screen, '\n')
      local rule
      for _, r in ipairs(input.rules) do
        local w = r.kind:match('^asks (%a+)$')
        if w and text:find(w, 1, true) then
          rule = r.id
        end
      end
      return { waiting = true, question = 'Shall I go on with it?', rule = rule, reason = 'fake', kind = nil }
    end },
  }
  for run = 1, 10 do
    local w = WORDS[run]
    local it = finish(P[9], 'Shall I go on with it?', 'J5-' .. w)
    eq(decided(P[9]).reason_code, 'no_rule', 'run ' .. run .. ': asked first')
    local completion = it.completion
    local n_in = #inputs(P[9])
    answer('asks ' .. w, 'Fine, ' .. w .. '.', 'No', 'This project', 'Not now')
    eq(wait_done(learn(P[9])), 'not_now', 'run ' .. run .. ': not now')
    vim.wait(150)
    eq(#inputs(P[9]), n_in, 'run ' .. run .. ': nothing sent')
    eq(#decisions_of(P[9], completion), 1, 'run ' .. run .. ': no decision after the save')
    check(waiting(P[9]) == it, 'run ' .. run .. ': still waiting')
    work(P[9])
    local calls = calls_with('J5-' .. w)
    finish(P[9], 'Shall I go on with it?', 'J5-' .. w)
    wait_until(function()
      return #inputs(P[9]) == n_in + 1
    end, 4000, 'run ' .. run .. ': the next turn replies')
    eq(inputs(P[9])[n_in + 1].text, 'Fine, ' .. w .. '.', 'run ' .. run .. ': with the new rule')
    eq(calls_with('J5-' .. w), calls + 1, 'run ' .. run .. ': judged once')
    vim.wait(100)
    eq(#inputs(P[9]), n_in + 1, 'run ' .. run .. ': replied once')
    work(P[9])
  end
end)

case('J6: the agent moves on before Send: refused and recorded, nothing sent', function()
  setup()
  judge_on(PROJ, 'show')
  finish(P[2], 'Shall I continue?', 'J6')
  decided(P[2])
  answer(DEF, 'Go on.', 'No', 'This project', function()
    F.work(P[2])
    F.finish(P[2], 'idle', screen('Anything else?', 'J6b'))
    return 'Send'
  end)
  local out = wait_done(learn(P[2]))
  check(type(out) == 'string' and out:find('^refused:') ~= nil, 'refused: ' .. tostring(out))
  eq(#inputs(P[2]), 0, 'nothing sent')
  local refused = records({ type = 'refused' })
  eq(#refused, 1, 'one refused record')
  eq(refused[1].rule, { list = KEY, id = 'P1' }, 'naming the rule')
  check(noted('Not sent: codex') >= 1, 'the reason shown')
end)

case('J7: a project rule change re-judges its waiting items once; a shared change all of them', function()
  setup()
  judge_on(PROJ, 'show')
  judge_on(PROJ2, 'show')
  assert(rules.save(KEY, { kind = 'asks which colour to paint', reply = 'Blue.', plan = false }))
  finish(P[2], 'Shall I continue?', 'J7-a')
  finish(P[5], 'Shall I continue?', 'J7-b')
  finish(P[6], 'Shall I continue?', 'J7-c')
  for _, id in ipairs({ P[2], P[5], P[6] }) do
    decided(id)
  end
  local n = #FJ.calls
  assert(rules.update(KEY, 'P1', { reply = 'Green.' }))
  local rid = records({ type = 'rule' })[#records({ type = 'rule' })].id
  wait_until(function()
    return #FJ.calls == n + 2
  end, 4000, 'two re-judges')
  for _, id in ipairs({ P[2], P[5] }) do
    decided(id)
    local list = decisions_of(id, waiting(id).completion)
    eq(#list, 2, id .. ': a second decision record')
    eq(list[2].judge.rejudge, { cause = 'rule_change', list = KEY, rule_record = rid }, id .. ': its cause')
  end
  eq(#decisions_of(P[6], waiting(P[6]).completion), 1, 'proj2 not re-judged')
  vim.wait(300)
  eq(#FJ.calls, n + 2, 'once each')
  assert(rules.update('shared', 'S1', { reply = 'Yes, continue.' }))
  wait_until(function()
    return #FJ.calls == n + 5
  end, 4000, 'three re-judges after the shared change')
  for _, id in ipairs({ P[2], P[5], P[6] }) do
    decided(id)
  end
  vim.wait(300)
  eq(#FJ.calls, n + 5, 'once each')
  -- After a restart the last decision of the turn is the one shown.
  local h = audit.history(PROJ, { terminal_id = 'term-' .. P[2] })
  eq(h.decided[waiting(P[2]).completion].judge.rejudge.list, 'shared', 'history keeps the last decision')
end)

case('J8: changes while a judge call runs: at most one more call, never two at once', function()
  setup()
  judge_on(PROJ, 'show')
  FJ.script = { { match = 'J8', result = function(input)
    return { waiting = true, question = 'Shall I continue?', reason = 'slow' }
  end, delay_ms = 500 } }
  local orig, inflight, most = FJ.judge, 0, 0
  FJ.judge = function(input, cb)
    inflight = inflight + 1
    most = math.max(most, inflight)
    return orig(input, function(...)
      inflight = inflight - 1
      cb(...)
    end)
  end
  local ok, err = pcall(function()
    finish(P[2], 'Shall I continue?', 'J8')
    decided(P[2])
    local n = #FJ.calls
    assert(rules.save(KEY, { kind = 'asks one', reply = 'One.', plan = false }))
    vim.wait(30)
    assert(rules.save(KEY, { kind = 'asks two', reply = 'Two.', plan = false }))
    vim.wait(30)
    assert(rules.save(KEY, { kind = 'asks three', reply = 'Three.', plan = false }))
    wait_until(function()
      return #FJ.calls == n + 2 and inflight == 0
    end, 4000, 'one call, then one more')
    decided(P[2])
    vim.wait(700)
    eq(#FJ.calls, n + 2, 'no third call')
    eq(most, 1, 'never two in flight')
  end)
  FJ.judge = orig
  assert(ok, err)
end)

case('J8b: a change missed while m is open is judged once after a cancel, with its cause', function()
  setup()
  judge_on(PROJ, 'show')
  assert(rules.save(KEY, { kind = 'asks which colour to paint', reply = 'Blue.', plan = false }))
  local it = finish(P[2], 'Shall I continue?', 'J8b')
  decided(P[2])
  local n = #FJ.calls
  local rid
  answer(DEF, function()
    assert(rules.update(KEY, 'P1', { reply = 'Red.' }))
    rid = records({ type = 'rule' })[#records({ type = 'rule' })].id
    return ESC
  end)
  eq(wait_done(learn(P[2])), nil, 'cancelled')
  wait_until(function()
    return #FJ.calls == n + 1
  end, 4000, 'one re-judge after the cancel')
  decided(P[2])
  vim.wait(300)
  eq(#FJ.calls, n + 1, 'exactly one')
  local list = decisions_of(P[2], it.completion)
  eq(list[#list].judge.rejudge, { cause = 'rule_change', list = KEY, rule_record = rid }, 'its cause')
end)

case('J9: a re-judge keeps every limit; a watched item is not re-judged', function()
  setup()
  judge_on(PROJ, 'auto')
  -- Five automatic replies in a row for w2's agent (earlier turns).
  for i = 1, 5 do
    assert(audit.append(PROJ, { id = audit.new_id(), type = 'authorized', authorized_by = 'judge', via = 'judge',
      item = 'waiting', agent = { name = 'codex', kind = 'codex', pane_id = P[2], terminal_id = 'term-' .. P[2],
      session = vim.NIL, seq = 1, completion = 100 + i } }))
  end
  local it = finish(P[2], 'Shall I continue?', 'J9-a')
  eq(decided(P[2]).reason_code, 'no_rule', 'asked first')
  finish(P[5], 'Shall I continue?', 'J9-b')
  decided(P[5])
  answer('Send', 'Not now')
  local sent
  inbox.reply(waiting(P[5]), 'ok', {}, function(o)
    sent = o
  end)
  wait_until(function()
    return sent ~= nil and #UI.queue == 0
  end, 4000, 'developer reply')
  eq(sent, 'sent', 'the developer replied to w5')
  local b_calls = calls_with('J9-b')
  FJ.script = { { match = 'J9', result = function()
    return { waiting = true, question = 'Shall I continue?', rule = 'S1', reason = 'fits S1' }
  end } }
  local n_in = #F.all_inputs()
  assert(rules.save(KEY, { kind = 'asks which colour to paint', reply = 'Blue.', plan = false }))
  wait_until(function()
    local d = waiting(P[2]) and waiting(P[2]).decision
    return type(d) == 'table' and d.reason_code == 'consecutive_limit'
  end, 4000, 're-judged into the limit')
  eq(#decisions_of(P[2], it.completion), 2, 'recorded')
  vim.wait(300)
  eq(#F.all_inputs(), n_in, 'nothing sent')
  eq(calls_with('J9-b'), b_calls, 'the watched item not re-judged')
end)

case('J10: a rule written by another Neovim re-judges once; own writes count once', function()
  setup()
  judge_on(PROJ, 'show')
  assert(rules.save(KEY, { kind = 'asks which colour to paint', reply = 'Blue.', plan = false }))
  rules.watch()
  check(rules._state.watch ~= nil, 'watching the rules folder')
  local it = finish(P[2], 'Shall I continue?', 'J10')
  decided(P[2])
  local n = #FJ.calls
  local child = TMP .. '/child-rules.lua'
  write(child, table.concat({
    'vim.opt.runtimepath:prepend(' .. vim.inspect(ROOT) .. ')',
    "assert(require('specforge.rules').save('shared', { kind = 'asks about the weather', reply = 'Sunny.', "
      .. 'plan = false }))',
  }, '\n'))
  local r = vim.system({ vim.v.progpath, '--headless', '--clean', '-l', child },
    { text = true, env = { XDG_STATE_HOME = vim.env.XDG_STATE_HOME, HOME = vim.env.HOME } }):wait()
  eq(r.code, 0, 'child saved: ' .. tostring(r.stderr))
  wait_until(function()
    return #FJ.calls == n + 1
  end, 2000, 're-judged through the watch')
  decided(P[2])
  local list = decisions_of(P[2], it.completion)
  eq(list[#list].judge.rejudge, { cause = 'rule_change', list = 'shared', rule_record = vim.NIL }, 'seen by the watch')
  vim.wait(500)
  eq(#FJ.calls, n + 1, 'once')
  assert(rules.save(KEY, { kind = 'asks which file to open', reply = 'main.lua.', plan = false }))
  wait_until(function()
    return #FJ.calls == n + 2
  end, 2000, 'own write re-judges')
  decided(P[2])
  vim.wait(700)
  eq(#FJ.calls, n + 2, 'own write counted once')
end)

---------------------------------------------------------------------------
-- US3: unknown project (J11–J12)
---------------------------------------------------------------------------

case('J11: an item of no known project says the judge is off and why m offers only the shared list', function()
  setup()
  judge_on(PROJ, 'show')
  local it = finish(P[7], 'Shall I continue?', 'J11')
  eq(it.project, nil, 'outside every project')
  eq(policy.lines(it), { 'judge: off (project unknown)' }, 'the judge line')
  T.open_dashboard()
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  press('i')
  inbox._view.sel = P[7]
  inbox._render_view()
  local view = table.concat(vim.api.nvim_buf_get_lines(inbox._view.buf, 0, -1, false), '\n')
  check(view:find('judge: off (project unknown)', 1, true) and view:find('\n[t] reply  [m] rule', 1, true), -- 019
    'shown with the m key\n' .. view)
  eq(#FJ.calls, 0, 'never judged')
  answer('asks whether to go on', 'Yes.', 'No', ESC)
  eq(wait_done(learn(P[7])), nil, 'cancelled at the list question')
  local p = prompts_of('select')[#prompts_of('select')]
  eq(p.prompt, 'Save to (project unknown: only the shared list, used in every project):', 'the list question')
  eq(p.items, { 'All projects' }, 'only the shared list')
  eq(#FJ.calls, 0, 'no kind-only call (no ai judge)')
  local g = vim.deepcopy(vim.g.specforge)
  g.judge = nil
  vim.g.specforge = g
  eq(policy.lines(it), {}, 'judge off everywhere: no line')
end)

case('J12: an item that loses its placement loses its judge mark', function()
  setup()
  judge_on(PROJ, 'show')
  finish(P[2], 'Shall I continue?', 'J12')
  decided(P[2])
  check(inbox.line_for(waiting(P[2])):find(' → would ask$') ~= nil, 'marked would ask')
  local n = #FJ.calls
  assert(registry.remove(PROJ))
  local done
  dashboard._refresh_all('full', function()
    done = true
  end)
  wait_until(function()
    return done and waiting(P[2]) and waiting(P[2]).project == nil
  end, 5000, 'placement lost')
  local it = waiting(P[2])
  eq(it.decision, nil, 'no decision')
  check(not inbox.line_for(it):find('→', 1, true), 'no suffix: ' .. inbox.line_for(it))
  eq(policy.lines(it), { 'judge: off (project unknown)' }, 'the judge line')
  vim.wait(300)
  eq(#FJ.calls, n, 'not judged again')
end)

---------------------------------------------------------------------------
-- US4: the starter rule (J13)
---------------------------------------------------------------------------

case('J13: S1 is built-in, offers Disable instead, and S restores it without overwriting', function()
  setup()
  check(not uv.fs_stat(rules.file('shared')), 'no shared.json yet')
  rules.open_view()
  local function view()
    return table.concat(vim.api.nvim_buf_get_lines(rules._view.buf, 0, -1, false), '\n')
  end
  local function on(id)
    local win = vim.fn.bufwinid(rules._view.buf)
    vim.api.nvim_set_current_win(win)
    for l, row in pairs(rules._view.rows) do
      if row.id == id and row.list == 'shared' then
        vim.api.nvim_win_set_cursor(win, { l, 0 })
      end
    end
  end
  local function act(k, id, ...)
    answer(...)
    if id then
      on(id)
    end
    vim.api.nvim_set_current_win(vim.fn.bufwinid(rules._view.buf))
    press(k)
    wait_until(function()
      return #UI.queue == 0
    end, 2000, 'rules view ' .. k)
    vim.wait(50)
  end
  check(view():find('  S1 built-in ✓ plan  ', 1, true) ~= nil, 'S1 built-in\n' .. view())
  check(view():find('[S] restore starter', 1, true) ~= nil, 'the key listed')
  assert(rules.save('shared', { kind = 'asks about the weather', reply = 'Sunny.', plan = false }))
  assert(rules.save(KEY, { kind = 'asks which colour to paint', reply = 'Blue.', plan = false }))
  local pbytes = read_file(rules.file(KEY))
  local function shared()
    return rules.read('shared')
  end
  local next_before = shared().next
  act('D', 'S1', 'Disable instead')
  eq(UI.prompts[#UI.prompts].prompt, 'S1 is the built-in starter rule. Disable it instead?', 'the question')
  eq(UI.prompts[#UI.prompts].items, { 'Disable instead', 'Delete', 'Cancel' }, 'the choices')
  eq(shared().rules[1].enabled, false, 'S1 disabled, kept')
  act('D', 'S1', 'Delete')
  check(shared().rules[1].id == 'S2', 'S1 deleted')
  act('S')
  local s = shared()
  local s1 = s.rules[1]
  eq({ s1.id, s1.kind, s1.reply, s1.plan, s1.enabled, s1.made.by },
    { 'S1', rules.STARTER.kind, rules.STARTER.reply, true, true, 'starter' }, 'S1 restored at the top')
  eq(s.rules[2].id, 'S2', 'S2 unchanged')
  eq(s.rules[2].reply, 'Sunny.', 'S2 kept')
  eq(s.next, next_before, 'next unchanged')
  eq(read_file(rules.file(KEY)), pbytes, 'the project file byte for byte')
  local rec = records({ type = 'rule' })
  eq({ rec[#rec].action, rec[#rec].after.id }, { 'restore', 'S1' }, 'a restore record')
  check(noted('S1 restored.') == 1, 'said restored')
  check(view():find('  S1 built-in ✓ plan  ', 1, true) ~= nil, 'built-in again')
  local mtime = uv.fs_stat(rules.file('shared')).mtime
  vim.wait(20)
  act('S')
  check(noted('S1 is already present.') == 1, 'already present')
  eq(uv.fs_stat(rules.file('shared')).mtime, mtime, 'nothing written')
  assert(rules.update('shared', 'S1', { reply = 'Yes, go on.' }))
  act('S')
  check(noted('S1 is already present.') == 2, 'already present after an edit')
  eq(shared().rules[1].reply, 'Yes, go on.', 'the edit kept')
  check(view():find('  S1 built-in ✓ plan  ', 1, true) ~= nil, 'an edited S1 stays built-in')
  -- Other rules keep the plain question.
  act('D', 'S2', 'Cancel')
  eq(UI.prompts[#UI.prompts].prompt, 'Delete S2?', 'other rules unchanged')
end)

---------------------------------------------------------------------------
-- US5: the kind and the overlap warning (J14–J15)
---------------------------------------------------------------------------

case('J14: the kind is the decision\'s or a suggested one, never the question', function()
  setup()
  local Q = 'Shall I continue with the counter?'
  -- (a) The decision has a kind.
  judge_on(PROJ, 'show')
  FJ.script = { { match = 'J14a', result = function()
    return { waiting = true, question = Q, reason = 'r', kind = 'asks whether to go on' }
  end } }
  finish(P[2], Q, 'J14a')
  decided(P[2])
  answer(ESC)
  wait_done(learn(P[2]))
  local p = prompts_of('input')[#prompts_of('input')]
  eq({ p.prompt, p.default }, { 'Kind of question: ', 'asks whether to go on' }, 'the decision\'s kind')
  work(P[2])
  -- (b) No kind: the ai judge (here the fake) suggests one.
  policy.JUDGES.ai = FAKE
  judge_on(PROJ, 'show', 'ai')
  local fail_kind = false
  FJ.script = { { match = 'J14', result = function(input)
    if #input.rules == 0 then
      if fail_kind then
        error('kind failed')
      end
      return { waiting = true, question = Q, reason = 'r', kind = 'asks to continue' }
    end
    return { waiting = true, question = Q, reason = 'r' }
  end } }
  finish(P[2], Q, 'J14b')
  eq(decided(P[2]).kind, nil, 'no kind in the decision')
  local n = #FJ.calls
  answer(ESC)
  wait_done(learn(P[2]))
  check(noted('Kind: suggesting…') == 1, 'suggesting shown')
  eq(#FJ.calls, n + 1, 'one kind-only call')
  eq(FJ.calls[n + 1].rules, {}, 'with an empty rules list')
  p = prompts_of('input')[#prompts_of('input')]
  eq({ p.prompt, p.default }, { 'Kind of question: ', 'asks to continue' }, 'the suggested kind')
  eq(#decisions_of(P[2], waiting(P[2]).completion), 1, 'no decision recorded by the kind-only call')
  -- (c) The suggestion fails.
  fail_kind = true
  answer(ESC)
  wait_done(learn(P[2]))
  p = prompts_of('input')[#prompts_of('input')]
  eq({ p.prompt, p.default }, { 'Kind of question (e.g. asks whether to continue with the next task): ', '' },
    'empty with the hint')
  -- (d) The judge off everywhere: no call.
  local g = vim.deepcopy(vim.g.specforge)
  g.judge = nil
  vim.g.specforge = g
  n = #FJ.calls
  answer(ESC)
  wait_done(learn(P[2]))
  eq(#FJ.calls, n, 'no call')
  p = prompts_of('input')[#prompts_of('input')]
  eq(p.default, '', 'empty')
  policy.JUDGES.ai = 'specforge.judges.ai'
  -- (e) The fixed judge gives no kind.
  local res
  require('specforge.judges.fixed').judge({ adapter_parse = { waiting = true, question = Q },
    rules = { { id = 'S1' } } }, function(r)
    res = r
  end)
  check(res and res.waiting and res.kind == nil, 'fixed: no kind ' .. vim.inspect(res))
  for _, x in ipairs(prompts_of('input')) do
    check(x.default ~= Q and not tostring(x.default):find('Shall I', 1, true), 'never the question: ' .. x.default)
  end
end)

case('J15: overlapping rules are shown in full before Save anyway or Cancel', function()
  setup()
  local function save(kind, reply, to, ...)
    answer(kind, reply, 'No', to, ...)
    local out = { done = false }
    rules.learn(PROJ, {}, function(r)
      out.done, out.value = true, r
    end)
    return wait_done(out, 'save ' .. kind)
  end
  check(save('Should I run the tests?', 'Yes.', 'This project') ~= nil, 'P1 saved, no warning')
  eq(#ECHO, 0, 'no warning')
  check(save('Should I not run the tests?', 'No.', 'This project', 'Cancel') == nil, 'Cancel saves nothing')
  local text = echoed()
  check(text:find('New rule (' .. vim.fs.basename(KEY) .. '): Should I not run the tests? → "No."', 1, true)
    and text:find('Overlaps P1 (' .. vim.fs.basename(KEY) .. '): Should I run the tests? → "Yes."', 1, true),
    'both rules in full\n' .. text)
  eq(UI.prompts[#UI.prompts].prompt, 'This rule overlaps P1. Save anyway?', 'the question')
  eq(UI.prompts[#UI.prompts].items, { 'Save anyway', 'Cancel' }, 'the choices')
  eq(#rules.read(KEY).rules, 1, 'nothing saved')
  ECHO = {}
  local p2 = save('Should I not run the tests?', 'No.', 'This project', 'Save anyway')
  eq(p2 and p2.id, 'P2', 'Save anyway saves')
  ECHO = {}
  check(save('asks about the weather', rules.STARTER.reply, 'All projects', 'Cancel') == nil, 'cancelled')
  check(echoed():find('Overlaps S1 (shared, built-in): ' .. rules.STARTER.kind, 1, true) ~= nil,
    'the same reply as S1\n' .. echoed())
  ECHO = {}
  check(save('asks which colour to use', 'Blue.', 'This project') ~= nil, 'saved')
  eq(#ECHO, 0, 'no warning for an unrelated kind')
  -- The rules view's edits check against the other rules.
  eq(rules.overlaps('Should I run the tests?', 'Yes.', KEY, 'P1')[1].id, 'P2', 'an edit skips its own rule')
  -- Review 1 N2: "asks" is a filler word.
  assert(rules.save(KEY, { kind = 'asks which colour', reply = 'Red.', plan = false }))
  eq(#rules.overlaps('asks which file', 'main.lua', KEY), 0, 'asks which colour / asks which file')
  check(UI.unexpected == nil, 'no unexpected dialog: ' .. tostring(UI.unexpected))
end)

---------------------------------------------------------------------------
-- US6: the input box (J16)
---------------------------------------------------------------------------

local function box_screen(content, above)
  return vim.list_extend(vim.deepcopy(above or {
    '> yes go on',
    '',
    '⏺ Done with T003. Should I continue with the next task?',
    '',
  }), {
    '╭──────────────────────────────────╮',
    '│ ' .. content .. string.rep(' ', 33 - vim.fn.strchars(content)) .. '│',
    '╰──────────────────────────────────╯',
    '  ? for shortcuts',
  })
end

-- Claude Code's input box between two rules, as captured in dogfooding
-- (D1): `prompt` plain, and `ansi` the same line with its colour codes.
local RULE = string.rep('─', 40)
local function rule_screen(prompt, above)
  local out = vim.deepcopy(above or { '⏺ If you were getting a dog tomorrow, what name would you pick?', '' })
  vim.list_extend(out, { RULE, prompt, RULE, '  018 [Opus 5.5 | ctx: 10%]', '  ⏵⏵ auto mode on (shift+tab to cycle)' })
  return out
end
local TYPED_ANSI = '\27[0m\27[38;2;168;168;168m\27[48;2;50;50;50m❯ \27[0m\27[38;2;255;255;255m\27[48;2;50;50;50mDorka'
  .. '\27[0m\27[48;2;50;50;50m        \27[0m'
local SUGGEST_PLAIN = "❯\194\160Only when she's in trouble"
local SUGGEST_ANSI = "❯\194\160\27[0m\27[2mOnly when she's in trouble\27[0m"

case('J16: the adapter reads the input box; the judge gets it as a fact it trusts', function()
  local claude = require('specforge.adapters.claude')
  local screens = {
    box_screen('>'),
    box_screen('> fix the bug please'),
    box_screen('> Try "refactor the parser"'),
    vim.split(T.CLAUDE_TRUST_SCREEN, '\n', { plain = true }),
    { 'Just some output', 'and more' },
  }
  local got, ready = {}, {}
  for i, sc in ipairs(screens) do
    got[i], ready[i] = claude.input_box(sc), claude.start_ready(sc)
  end
  -- Typed text without the coloured screen cannot be told from a suggestion.
  eq(got, { 'empty', 'unknown', 'empty', 'unknown', 'unknown' }, 'claude.input_box on plain screens')
  eq(ready, { true, false, true, false, false }, 'start_ready as before 018')
  -- With the coloured screen (D1): typed text is text, a dimmed suggestion is empty.
  local typed = rule_screen('❯ Dorka')
  local typed_ansi = rule_screen(TYPED_ANSI)
  eq(claude.input_box(typed, typed_ansi), 'text', 'typed, bright')
  eq(claude.input_box(rule_screen(SUGGEST_PLAIN), rule_screen(SUGGEST_ANSI)), 'empty', 'a dimmed suggestion')
  eq(claude.input_box(rule_screen(SUGGEST_PLAIN)), 'unknown', 'a suggestion without colours')
  eq(claude.input_box(rule_screen('❯\194\160')), 'empty', 'an empty box')
  local mixed = rule_screen("❯ Dorka\27[2m and more\27[0m")
  eq(claude.input_box(rule_screen('❯ Dorka and more'), mixed), 'text', 'typed text before a suggestion')
  -- Review 1 N1: colon-form truecolour is one parameter, not a dim code.
  local colon = rule_screen('❯ \27[38:2::255:255:2mDorka\27[0m')
  eq(claude.input_box(typed, colon), 'text', 'colon-form colour is not dimmed')
  eq(claude.start_ready(vim.split(T.CLAUDE_READY_SCREEN, '\n', { plain = true })), true, "008's ready screen")
  eq(policy.input_box(require('specforge.adapters.generic'), screens[1]), 'unknown', 'generic: unknown')
  eq(policy.input_box({ input_box = function()
    error('boom')
  end }, screens[1]), 'unknown', 'a raising adapter: unknown')
  eq(policy.input_box({ input_box = function()
    return 'full'
  end }, screens[1]), 'unknown', 'another value: unknown')
  setup()
  judge_on(PROJ, 'show')
  finish_screen(P[8], table.concat(box_screen('>'), '\n'))
  decided(P[8])
  local call = FJ.calls[#FJ.calls]
  eq(call.facts.input_box, 'empty', 'the judge input')
  local d = details(waiting(P[8]))
  check(d:find('input box empty\n', 1, true) or d:sub(-#'input box empty') == 'input box empty', 'facts line\n' .. d)
  local prompt = provider.judge_prompt(call)
  check(prompt:find("input box: empty (read by the agent's adapter)", 1, true) ~= nil, 'the prompt fact')
  check(prompt:find('trust it over your own reading of the screen', 1, true) ~= nil, 'the trust instruction')
  check(prompt:find('tasks: 3/8 done', 1, true) ~= nil, 'the task fact')
  check(prompt:find('never the question itself', 1, true) ~= nil, 'the kind instruction')
  eq(records({ type = 'decision' })[1].judge.facts.input_box, 'empty', 'stored with the decision')
end)

case('J17 (dogfooding D1): a reply is never typed onto unsent text in the input box', function()
  setup()
  judge_on(PROJ, 'show')
  local above = { '> Ask me a question about dog names.', '',
    '⏺ If you were getting a dog tomorrow, what name would you pick?', '' }
  local function show(plain, ansi)
    F.set_screen(P[8], 'visible', table.concat(rule_screen(plain, above), '\n'))
    F.set_screen(P[8], 'ansi', ansi and table.concat(rule_screen(ansi, above), '\r\n') or nil)
  end
  F.screens[P[8]] = {}
  show('❯\194\160', '❯\194\160')
  F.finish(P[8], 'idle', nil)
  wait_until(function()
    return waiting(P[8]) ~= nil
  end, 4000, 'waiting')
  eq(decided(P[8]).facts.input_box, 'empty', 'judged with an empty box')
  -- The developer types into the pane and leaves it there.
  show('❯ Dorka', TYPED_ANSI)
  answer('asks ' .. 'dogname', 'Dorka', 'No', 'This project', 'Send')
  local out = wait_done(learn(P[8]))
  eq(out, 'refused:input_not_empty', 'Send refused')
  eq(#inputs(P[8]), 0, 'nothing typed')
  local refused = records({ type = 'refused' })
  eq({ #refused, refused[1].reason, refused[1].rule and refused[1].rule.id }, { 1, 'input_not_empty', 'P1' },
    'recorded with the rule')
  check(noted("Not sent: there is unsent text in claude's input box.") == 1, 'said why')
  local function reply(text, ...)
    answer('Send', ...)
    local sent
    inbox.reply(waiting(P[8]), text, {}, function(o)
      sent = o
    end)
    wait_until(function()
      return sent ~= nil
    end, 4000, 't reply')
    return sent
  end
  eq(reply('Rex'), 'refused:input_not_empty', 't reply refused too')
  -- Deleted: Claude Code shows its dimmed suggestion; that is not text.
  show(SUGGEST_PLAIN, SUGGEST_ANSI)
  eq(reply('Rex', 'Not now'), 'sent', 'sent with only a suggestion in the box')
  eq(inputs(P[8])[1].text, 'Rex', 'only the reply')
end)

---------------------------------------------------------------------------
-- Review 1 fixes (J18–J20)
---------------------------------------------------------------------------

case('J18 (Review 1 B1): a re-judge never sends a second automatic reply in a turn', function()
  setup()
  judge_on(PROJ, 'auto', FAKE, { max_consecutive = 20 })
  local g = vim.deepcopy(vim.g.specforge)
  g.inbox.confirm_ms = 300
  vim.g.specforge = g
  assert(rules.save(KEY, { kind = 'asks whether to go on', reply = 'Go on.', plan = false }))
  FJ.script = { { match = 'B1T', result = function()
    return { waiting = true, question = 'Shall I go on?', rule = 'P1', reason = 'fits P1' }
  end } }
  local it = finish(P[1], 'Shall I go on?', 'B1T')
  wait_until(function()
    return #inputs(P[1]) == 1
  end, 4000, 'the automatic reply')
  -- The agent does not take it: the same turn stays waiting.
  wait_until(function()
    return #records({ type = 'not_confirmed' }) == 1
  end, 4000, 'not confirmed')
  wait_until(function()
    return type(it.decision) == 'table' and waiting(P[1]) == it
  end, 4000, 'still waiting')
  local calls = #FJ.calls
  assert(rules.save(KEY, { kind = 'asks something unrelated', reply = 'Unrelated.', plan = false }))
  wait_until(function()
    return #FJ.calls > calls and type(it.decision) == 'table' and not it.rejudging
  end, 4000, 'the re-judge')
  vim.wait(300)
  eq(#inputs(P[1]), 1, 'no second reply')
  eq({ it.decision.outcome, it.decision.reason_code }, { 'asked', 'judge_replied' }, 'asked instead')
  eq(audit.reason_text('judge_replied'), 'the judge already replied in this turn', 'reason text')
end)

case('J19 (Review 1 L1): while m is open the judge only asks; a skipped Send is explained', function()
  setup()
  judge_on(PROJ, 'auto', FAKE, { max_consecutive = 20 })
  assert(rules.save(KEY, { kind = 'asks whether to go on', reply = 'Go on.', plan = false }))
  local fits = false
  FJ.script = { { match = 'L1T', result = function()
    return { waiting = true, question = 'Shall I go on?', rule = fits and 'P1' or nil, reason = 'x' }
  end, delay_ms = 400 } }
  finish(P[1], 'Shall I go on?', 'L1T')
  eq(decided(P[1]).reason_code, 'no_rule', 'asked first')
  fits = true
  assert(rules.update(KEY, 'P1', { reply = 'Go on now.' })) -- a re-judge starts (400 ms)
  vim.wait(50)
  local it = waiting(P[1])
  check(it.rejudging, 're-judge running')
  -- m while it runs; the kind dialog stays open until the re-judge is done.
  answer(function()
    vim.wait(4000, function()
      return not it.rejudging and type(it.decision) == 'table'
    end)
    return 'asks zulu yankee'
  end, 'Zulu.', 'No', 'This project', 'Not now')
  local out = wait_done(learn(P[1]))
  eq(#inputs(P[1]), 0, 'nothing sent while the rule was being saved')
  eq(it.decision.reason_code, 'rule_being_saved', 'the re-judge asked')
  eq(out, 'not_now', 'Send still offered')
end)

case('J19b (Review 1 L1): an item answered while m is open: Send is not offered, and that is said', function()
  setup()
  judge_on(PROJ, 'show', FAKE)
  local it2 = finish(P[2], 'Which colour?', 'L1U')
  decided(P[2])
  answer(function()
    table.insert(UI.queue, 1, 'Send') -- the reply's own question
    table.insert(UI.queue, 2, ESC) -- and the offer to save it as a rule
    inbox.reply(it2, 'Blue', {}, function() end)
    vim.wait(4000, function()
      return #inputs(P[2]) == 1 and inbox._state.watches[P[2]] ~= nil
    end)
    return 'asks colour'
  end, 'Red', 'No', 'This project')
  local out2 = wait_done(learn(P[2]))
  eq(out2 and out2.id, 'P1', 'saved, no Send question')
  check(noted('was answered meanwhile, so nothing to send') == 1, 'said why')
end)

case('J20 (Review 1 L2): a rules change during a send of another item is judged after it', function()
  setup()
  judge_on(PROJ, 'show', FAKE)
  FJ.script = { { match = 'L2T', result = function()
    return { waiting = true, question = 'Which colour?', reason = 'x' }
  end } }
  local other = finish(P[2], 'Which colour?', 'L2T')
  eq(decided(P[2]).reason_code, 'no_rule', 'asked first')
  -- A developer reply to the claude agent; its input box read is held.
  F.set_screen(P[8], 'visible', table.concat(rule_screen('❯\194\160'), '\n'))
  local it8 = finish_screen(P[8], table.concat(rule_screen('❯\194\160'), '\n'))
  decided(P[8])
  local orig = herdr.read_pane_ansi
  local release
  herdr.read_pane_ansi = function(id, cb)
    if id == P[8] then
      release = function()
        orig(id, cb)
      end
    else
      orig(id, cb)
    end
  end
  local sent
  answer('Send', 'Not now')
  inbox.reply(it8, 'Rex', {}, function(o)
    sent = o
  end)
  wait_until(function()
    return release ~= nil
  end, 4000, 'send in progress')
  check(inbox._state.sending, 'sending')
  local calls = calls_with('L2T')
  assert(rules.save(KEY, { kind = 'asks which colour', reply = 'Red.', plan = false }))
  vim.wait(400)
  eq(calls_with('L2T'), calls, 'not judged during the send')
  eq(other.rejudge_due ~= nil, true, 'due')
  herdr.read_pane_ansi = orig
  release()
  wait_until(function()
    return sent ~= nil
  end, 4000, 'send ended')
  wait_until(function()
    return calls_with('L2T') > calls
  end, 4000, 'judged after the send')
end)

---------------------------------------------------------------------------
-- Review 2 fixes (J21–J23)
---------------------------------------------------------------------------

case('J21 (Review 2 L1): cancelling m judges again a turn that was held', function()
  setup()
  judge_on(PROJ, 'auto', FAKE, { max_consecutive = 20 })
  assert(rules.save(KEY, { kind = 'asks whether to go on', reply = 'Go on.', plan = false }))
  FJ.script = { { match = 'MCT', result = function()
    return { waiting = true, question = 'Shall I go on?', rule = 'P1', reason = 'fits P1' }
  end, delay_ms = 400 } }
  local it = finish(P[1], 'Shall I go on?', 'MCT')
  answer(function()
    vim.wait(3000, function()
      return type(it.decision) == 'table'
    end)
    eq(it.decision.reason_code, 'rule_being_saved', 'held while m is open')
    return ESC
  end)
  eq(wait_done(learn(P[1])), nil, 'cancelled')
  wait_until(function()
    return #inputs(P[1]) == 1
  end, 4000, 'the rule reply after the cancel')
  eq(inputs(P[1])[1].text, 'Go on.', 'the rule reply')
end)

case('J22 (Review 2 L2): a re-judge due during a send runs after a connection hand-over', function()
  setup()
  judge_on(PROJ, 'show', FAKE)
  FJ.script = { { match = 'L2H', result = function()
    return { waiting = true, question = 'Which colour?', reason = 'x' }
  end } }
  local other = finish(P[2], 'Which colour?', 'L2H')
  eq(decided(P[2]).reason_code, 'no_rule', 'asked first')
  local it8 = finish_screen(P[8], table.concat(rule_screen('❯\194\160'), '\n'))
  decided(P[8])
  local orig = herdr.read_pane_ansi
  local held
  herdr.read_pane_ansi = function(id, cb)
    if id == P[8] then
      held = true -- the request in flight never calls back
    else
      orig(id, cb)
    end
  end
  answer('Send')
  inbox.reply(it8, 'Rex', {}, function() end)
  wait_until(function()
    return held
  end, 4000, 'send in progress')
  local calls = calls_with('L2H')
  assert(rules.save(KEY, { kind = 'asks which colour', reply = 'Red.', plan = false }))
  vim.wait(300)
  eq(other.rejudge_due ~= nil, true, 'due')
  herdr.read_pane_ansi = orig
  inbox.handover()
  wait_until(function()
    return calls_with('L2H') > calls
  end, 4000, 'judged after the hand-over')
  eq(#inputs(P[8]), 0, 'the cancelled send typed nothing')
end)

case('J23 (Review 2 N1): m during an automatic send stops it; Send is not offered once the judge replied', function()
  setup()
  judge_on(PROJ, 'auto', FAKE, { max_consecutive = 20 })
  local g = vim.deepcopy(vim.g.specforge)
  g.inbox.confirm_ms = 300
  vim.g.specforge = g
  assert(rules.save(KEY, { kind = 'asks whether to go on', reply = 'Go on.', plan = false }))
  FJ.script = { { match = 'MBT', result = function()
    return { waiting = true, question = 'Shall I go on?', rule = 'P1', reason = 'fits P1' }
  end } }
  local orig = herdr.fresh_snapshot
  local cont
  herdr.fresh_snapshot = function(cb)
    if not cont then
      cont = function()
        herdr.fresh_snapshot = orig
        orig(cb)
      end
    else
      orig(cb)
    end
  end
  local it = finish(P[1], 'Shall I go on?', 'MBT')
  wait_until(function()
    return cont ~= nil
  end, 4000, 'automatic send in its fresh checks')
  answer(function()
    cont()
    vim.wait(2000, function()
      return not inbox._state.sending
    end)
    return 'asks zulu yankee'
  end, 'Zulu.', 'No', 'This project', 'Send')
  local out = wait_done(learn(P[1]))
  eq(#records({ type = 'refused', reason = 'rule_being_saved' }), 1, "the judge's reply refused")
  eq(out, 'sent', 'Send offered and sent')
  eq(vim.tbl_map(function(x)
    return x.text
  end, inputs(P[1])), { 'Zulu.' }, 'only the developer reply')
  -- Next turn: the judge replies, the agent does not take it, then m.
  work(P[1])
  FJ.script = { { match = 'MBU', result = function()
    return { waiting = true, question = 'Shall I go on?', rule = 'P1', reason = 'fits P1' }
  end } }
  finish(P[1], 'Shall I go on?', 'MBU')
  wait_until(function()
    return #inputs(P[1]) == 2 and #records({ type = 'not_confirmed' }) >= 1
  end, 4000, 'judge reply, not taken')
  wait_until(function()
    return inbox._state.watches[P[1]] == nil
  end, 4000, 'watch ended')
  answer('asks xray', 'Xray.', 'No', 'This project')
  local out2 = wait_done(learn(P[1]))
  eq(type(out2) == 'table' and out2.id, 'P3', 'saved, no Send question')
  check(noted('was answered meanwhile, so nothing to send') == 1, 'said why')
  eq(#inputs(P[1]), 2, 'nothing more sent')
end)

for _, c in ipairs(CASES) do
  T.test(c[1], c[2])
end
T.report()
