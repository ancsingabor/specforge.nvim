-- Headless acceptance runner for Feature 016 (projects stay in sync across
-- tabs).
--   nvim --headless --clean -l tests/sync.lua
-- Cases S1–S8 of specs/016-projects-sync-across-tabs/quickstart.md. Uses
-- isolated editor state (every XDG_* folder and HOME point at a temporary
-- folder), scratch git checkouts, the scripted fake Herdr server of
-- tests/support.lua and tests/fixtures/fake_judge.lua. The "other tab" is a
-- child `nvim --headless --clean -l` with the same state folder, so registry
-- changes really come from another process. The real Herdr and the
-- maintainer's state are never reached. Exits nonzero on any failed
-- assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfs-XXXXXX')))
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
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.columns, vim.o.lines = 240, 80

local T = dofile(ROOT .. '/tests/support.lua')
local herdr = require('specforge.herdr')
local dashboard = require('specforge.dashboard')
local registry = require('specforge.registry')
local observer = require('specforge.observer')
local inbox = require('specforge.inbox')
local policy = require('specforge.policy')
local watch = require('specforge.watch')
local ui = require('specforge.ui')
local FJ = require('tests.fixtures.fake_judge')
local S = T.S
local check, eq, wait_until, test = T.check, T.eq, T.wait_until, T.test
local fake_herdr, make_checkout, register, write, git = T.fake_herdr, T.make_checkout, T.register, T.write, T.git
local pane, snapshot = T.pane, T.snapshot
local lines, text, open_dashboard, press = T.lines, T.text, T.open_dashboard, T.press

local NOTES = {}
vim.notify = function(msg, level)
  NOTES[#NOTES + 1] = { msg = tostring(msg), level = level }
end

local function noted(s, level)
  local n = 0
  for _, x in ipairs(NOTES) do
    if x.msg:find(s, 1, true) and (level == nil or x.level == level) then
      n = n + 1
    end
  end
  return n
end

---------------------------------------------------------------------------
-- Fixture: alpha, beta and beta's linked worktree beta-002 (synthetic)
---------------------------------------------------------------------------

local A = make_checkout('alpha')
local B = make_checkout('beta')
-- Outside beta's folder, so it belongs to no registered checkout unless it
-- is registered itself.
git(B, 'worktree', 'add', '-q', '-b', '002-weekly', TMP .. '/beta-002')
local B2 = uv.fs_realpath(TMP .. '/beta-002')
write(B2 .. '/specs/002-weekly/spec.md', '# Spec 002-weekly\n')
local EXTRA = {} -- more scratch checkouts, made once
for i, name in ipairs({ 'gamma', 'delta', 'eps', 'zeta', 'eta' }) do
  EXTRA[i] = make_checkout(name)
end

local AGENT = 'w1:p1' -- the agent in beta-002
local FAKE = 'tests.fixtures.fake_judge'
local F -- the current fake server

local function screen(question)
  return 'build output\nmore output\n\n' .. question .. '\n> '
end

--- The other tab: a separate Neovim with the same state folder runs `lua`.
local n_child = 0
local function other_tab(lua)
  n_child = n_child + 1
  local file = string.format('%s/child-%d.lua', TMP, n_child)
  write(file, 'vim.opt.runtimepath:prepend(' .. string.format('%q', ROOT) .. ')\n'
    .. "local registry = require('specforge.registry')\n" .. lua .. '\n')
  local r = vim.system({ 'nvim', '--headless', '--clean', '-l', file },
    { env = { HERDR_SOCKET_PATH = TMP .. '/no-herdr.sock' }, text = true }):wait()
  assert(r.code == 0, 'other tab failed: ' .. tostring(r.stderr))
end

local function setup(opts)
  opts = opts or {}
  NOTES = {}
  FJ.reset()
  policy._reset()
  vim.g.specforge = {
    inbox = { confirm_ms = 2000 },
    judge = { projects = { [B] = { mode = 'show', judge = FAKE } } },
  }
  register(A)
  register(B)
  local s = snapshot({ pane(AGENT, 'w1', { agent = 'codex', cwd = B2 }) })
  for _, a in ipairs(s.agents) do
    a.state_change_seq, a.completion_seq = 1, vim.NIL
  end
  F = fake_herdr({ snapshot = s, screens = { [AGENT] = { visible = '✻ Working… (3s · esc to interrupt)\n' } } })
  if not opts.no_server then
    F.start()
  end
  open_dashboard()
  if not opts.no_server then
    wait_until(function()
      return herdr.status() == 'live' and S.agents ~= nil and not S.stale
    end, 4000, 'dashboard live')
  end
end

local function in_list(list, id)
  for _, v in ipairs(list or {}) do
    if v.pane_id == id then
      return true
    end
  end
  return false
end

local function placed_under(path, fid, id)
  local a = S.agents
  return a and a.by_feature[path] and in_list(a.by_feature[path][fid], id) or false
end

local function outside(id)
  return S.agents and in_list(S.agents.outside_views, id) or false
end

--- The line of a checkout's own row (project or worktree), and its number.
local function row_line(path)
  for lnum, l in ipairs(lines()) do
    local row = S.rows[lnum]
    if row and (row.kind == 'project' or row.kind == 'worktree') and row.path == path then
      return l, lnum
    end
  end
end

local function herdr_row()
  for lnum, l in ipairs(lines()) do
    if l:match('^Herdr') then
      return l, lnum
    end
  end
end

--- The style marks on line lnum (1-based), as { col_start, col_end, group }.
local function marks_on(lnum)
  local out = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(S.buf, ui.NS, { lnum - 1, 0 }, { lnum - 1, -1 }, { details = true })) do
    out[#out + 1] = { m[3], m[4].end_col, m[4].hl_group }
  end
  return out
end

local function styled(lnum, word, group)
  local l = lines()[lnum]
  local a = l:find(word, 1, true)
  if not a then
    return false
  end
  for _, m in ipairs(marks_on(lnum)) do
    if m[1] == a - 1 and m[2] == a - 1 + #word and m[3] == group then
      return true
    end
  end
  return false
end

local function full_refresh()
  local done
  dashboard._refresh_all('full', function()
    done = true
  end)
  wait_until(function()
    return done
  end, 5000, 'full refresh')
end

--- Count calls of t[k] while fn runs; returns the count and the arguments.
local function spying(t, k, fn)
  local orig, calls = t[k], {}
  t[k] = function(...)
    calls[#calls + 1] = { ... }
    return orig(...)
  end
  local ok, err = pcall(fn, calls)
  t[k] = orig
  if not ok then
    error(err, 0)
  end
  return calls
end

---------------------------------------------------------------------------
-- US1: registry changes reach every tab and the judge
---------------------------------------------------------------------------

test('S1: a worktree registered in another tab is listed, placed and judged within 5 s', function()
  setup()
  check(outside(AGENT), 'before: the agent is outside registered projects')
  other_tab(string.format('assert(registry.add(%q))', B2))
  wait_until(function()
    return S.members[B2] and placed_under(B2, '002-weekly', AGENT)
  end, 5000, 'beta-002 listed and its agent placed')
  check(not outside(AGENT), 'not outside any more')
  check(not (S.agents.unknown[B2] and in_list(S.agents.unknown[B2], AGENT)), 'not under feature unknown')
  F.finish(AGENT, 'idle', screen('Proceed with the plan?'))
  wait_until(function()
    local it = inbox.item_for(AGENT)
    return it and it.workspace == B2 and it.main == B
  end, 5000, 'inbox placement names the worktree and its main checkout')
  wait_until(function()
    return #FJ.calls >= 1
  end, 5000, 'the judge judged the turn')
  vim.wait(300)
  eq(#FJ.calls, 1, 'judged once')
  check(table.concat(FJ.calls[1].screen or {}, '\n'):find('Proceed with the plan?', 1, true), 'the agent\'s screen')
end)

test('S2: a worktree removed in another tab is dropped and no longer judged', function()
  register(B2)
  setup()
  wait_until(function()
    return placed_under(B2, '002-weekly', AGENT)
  end, 5000, 'placed at start')
  other_tab(string.format('assert(registry.remove(%q))', B2))
  wait_until(function()
    return not S.members[B2] and S.projects[B2] == nil and outside(AGENT)
  end, 5000, 'beta-002 dropped')
  check(not text():find('beta-002', 1, true), 'no line names beta-002:\n' .. text())
  local it = inbox.item_for(AGENT)
  check(not it or it.workspace ~= B2, 'the inbox has no placement for it')
  local n = #FJ.calls
  F.finish(AGENT, 'idle', screen('Proceed with the plan?'))
  vim.wait(2000)
  eq(#FJ.calls, n, 'no judge call for the removed worktree')
end)

test('S3: a burst of registrations is read once; the background watcher follows too', function()
  setup()
  local calls = spying(registry, 'list', function()
    other_tab(string.format('for _, p in ipairs({ %q, %q, %q }) do assert(registry.add(p)) end',
      EXTRA[1], EXTRA[2], EXTRA[3]))
    vim.wait(2500)
  end)
  eq(#calls, 1, 'one registry read for the burst')
  for i = 1, 3 do
    check(vim.tbl_contains(S.order, EXTRA[i]), 'listed: ' .. EXTRA[i])
  end
  -- The background watcher (dashboard closed) follows the registry too.
  dashboard.close()
  wait_until(function()
    return watch.running()
  end, 2000, 'watcher running')
  other_tab(string.format('assert(registry.add(%q))', EXTRA[4]))
  wait_until(function()
    return vim.tbl_contains(watch._state.order, EXTRA[4])
  end, 5000, 'the background watcher lists the new checkout')
  other_tab(string.format('assert(registry.remove(%q))', EXTRA[1]))
  wait_until(function()
    return not vim.tbl_contains(watch._state.order, EXTRA[1])
  end, 5000, 'the background watcher drops a removed checkout')
end)

---------------------------------------------------------------------------
-- US2: a tab shown again is current, or says how old it is
---------------------------------------------------------------------------

test('S5: shown again refreshes everything, at most once per 10 s', function()
  setup()
  --- Fire, wait for any refresh to finish; count checkout reads, registry
  --- reads, snapshot requests and new subscriptions.
  local function round(fire)
    local before_snap, before_sub = F.count('session.snapshot'), F.count('events.subscribe')
    local n_lists
    local reads = spying(observer, 'read_project', function()
      n_lists = #spying(registry, 'list', function()
        fire()
        vim.wait(100)
        wait_until(function()
          return S.refresh_running == nil
        end, 5000, 'refresh finished')
        vim.wait(300)
      end)
    end)
    return #reads, n_lists, F.count('session.snapshot') - before_snap, F.count('events.subscribe') - before_sub
  end
  S.last_full = nil
  local reads, lists, snaps, subs = round(function()
    vim.api.nvim_exec_autocmds('FocusGained', {})
  end)
  eq({ reads, snaps >= 1, subs >= 1 }, { 2, true, true }, 'FocusGained: every checkout and Herdr re-read')
  check(lists >= 1, 'FocusGained: the registry re-read')
  vim.wait(1000)
  reads, lists, snaps = round(function()
    vim.api.nvim_exec_autocmds('FocusGained', {})
  end)
  eq({ reads, lists, snaps }, { 0, 0, 0 }, 'FocusGained again within 10 s: skipped')
  S.last_full = vim.uv.now() - 11000
  reads = round(function()
    vim.api.nvim_exec_autocmds('BufEnter', { buffer = S.buf })
  end)
  eq(reads, 2, 'BufEnter on the dashboard: refreshed')
  S.last_full = vim.uv.now() - 11000
  reads = round(function()
    vim.cmd('tabnew')
    vim.cmd('tabprevious')
  end)
  eq(reads, 2, 'TabEnter into its tab page: refreshed once')
  vim.cmd('tabnext')
  S.last_full = vim.uv.now() - 11000
  reads = round(function()
    vim.api.nvim_exec_autocmds('FocusGained', {})
  end)
  eq(reads, 0, 'FocusGained while not shown in the current tab page: no refresh')
  vim.cmd('tabclose')
end)

test('S6: old data shows its age in SpecForgeStale; Herdr line too', function()
  setup()
  local l, lnum = row_line(A)
  check(l and l:find('observed %d%d%d%d%-%d%d%-%d%d'), 'fresh: absolute time')
  S.projects[A].obs.time = os.time() - 17 * 3600
  local f1 = S.projects[A].obs.features[1]
  f1.time = os.time() - 17 * 3600
  S.expanded['p:' .. A] = true
  local orig = observer.read_project
  observer.read_project = function(path, cb)
    if path == A then
      return cb({ ok = false, error = 'test failure' })
    end
    return orig(path, cb)
  end
  local ok, err = pcall(full_refresh)
  observer.read_project = orig
  assert(ok, err)
  l, lnum = row_line(A)
  check(l:find('observed 17 h ago', 1, true), 'age shown: ' .. l)
  check(not l:find('%d%d%d%d%-%d%d%-%d%d'), 'no absolute date: ' .. l)
  check(styled(lnum, 'observed 17 h ago', 'SpecForgeStale'), 'age styled SpecForgeStale')
  -- Review 1 L3: the feature rows under it show their age too.
  local frow
  for n, row in pairs(S.rows) do
    if row.kind == 'feature' and row.path == A and row.fid == f1.id then
      frow = n
    end
  end
  check(frow and lines()[frow]:find('observed 17 h ago', 1, true), 'feature row age: ' .. tostring(frow and lines()[frow]))
  check(styled(frow, 'observed 17 h ago', 'SpecForgeStale'), 'feature row age styled SpecForgeStale')
  full_refresh()
  l = row_line(A)
  check(l:find('observed %d%d%d%d%-%d%d%-%d%d'), 'read again: absolute time back: ' .. l)
  check(not l:find(' ago', 1, true), 'no age when fresh')
  -- Herdr line: the stream drops and Herdr is gone: uncertain.
  local hl = herdr_row()
  check(not hl:find('last read', 1, true), 'live and current: no age')
  F.stop()
  wait_until(function()
    return herdr.status() == 'uncertain' and S.herdr and S.herdr.status == 'uncertain'
  end, 4000, 'uncertain')
  S.herdr.confirmed_at = os.time() - 180
  dashboard._render()
  local hlnum
  hl, hlnum = herdr_row()
  check(hl:find('last read 3 min ago', 1, true), 'Herdr line age: ' .. hl)
  check(styled(hlnum, 'last read 3 min ago', 'SpecForgeStale'), 'Herdr age styled SpecForgeStale')
  -- FR-008: the group links to DiagnosticWarn and yields to a user's own.
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeStale' }).link, 'DiagnosticWarn', 'default link')
  vim.api.nvim_set_hl(0, 'SpecForgeStale', { fg = '#ff0000' })
  ui.setup()
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeStale' }).fg, 0xff0000, "the user's definition is kept")
  vim.api.nvim_set_hl(0, 'SpecForgeStale', {})
  ui.setup()
  eq(dashboard._age_text(os.time() - 30), 'just now', 'age: under a minute')
  eq(dashboard._age_text(os.time() - 50 * 3600), '2 d ago', 'age: days')
end)

test('S7: without Herdr, no trigger starts a Herdr process or an extra connection attempt', function()
  local saved = herdr.BACKOFF_MS
  herdr.BACKOFF_MS = { 200, 200, 200, 200, 200 }
  local function guarded(label)
    local procs, reqs, subs = {}, {}, 0
    local o_sys, o_job, o_req, o_sub = vim.system, vim.fn.jobstart, herdr.request, herdr.subscribe
    vim.system = function(cmd, ...)
      procs[#procs + 1] = type(cmd) == 'table' and cmd[1] or tostring(cmd)
      return o_sys(cmd, ...)
    end
    vim.fn.jobstart = function(cmd, ...)
      procs[#procs + 1] = type(cmd) == 'table' and cmd[1] or tostring(cmd)
      return o_job(cmd, ...)
    end
    herdr.request = function(method, ...)
      reqs[#reqs + 1] = method
      return o_req(method, ...)
    end
    herdr.subscribe = function(...)
      subs = subs + 1
      return o_sub(...)
    end
    local ok, err = pcall(function()
      press('r')
      vim.wait(300)
      S.last_full = nil
      vim.api.nvim_exec_autocmds('FocusGained', {})
      vim.wait(300)
      other_tab(string.format('assert(registry.add(%q))', EXTRA[5]))
      wait_until(function()
        return S.members[EXTRA[5]] and S.refresh_running == nil
      end, 5000, label .. ': registry change seen')
      vim.wait(300)
    end)
    vim.system, vim.fn.jobstart, herdr.request, herdr.subscribe = o_sys, o_job, o_req, o_sub
    assert(ok, err)
    for _, p in ipairs(procs) do
      check(vim.fs.basename(tostring(p)) ~= 'herdr', label .. ': no herdr process')
    end
    for _, m in ipairs(reqs) do
      eq(m, 'ping', label .. ': only the back-off timer\'s ping')
    end
    eq(subs, 0, label .. ': no subscription attempt')
  end
  local ok, err = pcall(function()
    setup({ no_server = true })
    wait_until(function()
      return herdr.status() == 'unavailable'
    end, 4000, 'unavailable')
    guarded('absent')
    registry.remove(EXTRA[5])
    vim.wait(2500)
    -- Uncertain: live, then the stream drops and Herdr is gone.
    F.start()
    wait_until(function()
      return herdr.status() == 'live'
    end, 5000, 'live')
    F.stop()
    wait_until(function()
      return herdr.status() == 'uncertain'
    end, 4000, 'uncertain')
    guarded('uncertain')
  end)
  herdr.BACKOFF_MS = saved
  registry.remove(EXTRA[5])
  assert(ok, err)
end)

---------------------------------------------------------------------------
-- US3: r re-reads everything
---------------------------------------------------------------------------

test('S4: with the watch broken, one warning; r still re-reads the registry and Herdr', function()
  local orig = vim.uv.new_fs_event
  vim.uv.new_fs_event = function()
    return nil, 'test: no fs events'
  end
  registry._watch_state.failed_logged = false
  local ok, err = pcall(function()
    setup()
    vim.wait(100)
    eq(noted('could not watch the project registry', vim.log.levels.WARN), 1, 'one warning')
    other_tab(string.format('assert(registry.add(%q))', B2))
    vim.wait(2500)
    check(not S.members[B2], 'not seen without the watch')
    local snaps = F.count('session.snapshot')
    press('r')
    wait_until(function()
      return S.members[B2] and S.refresh_running == nil and F.count('session.snapshot') > snaps
    end, 5000, 'r lists it and re-reads Herdr')
    eq(noted('could not watch the project registry'), 1, 'still one warning')
  end)
  vim.uv.new_fs_event = orig
  registry._watch_state.failed_logged = false
  assert(ok, err)
end)

test('S8: r catches a state change Herdr sent no event for, and says events were missed', function()
  setup()
  local function view()
    for _, v in ipairs(S.agents.outside_views or {}) do
      if v.pane_id == AGENT then
        return v
      end
    end
  end
  eq(view().state, 'working', 'working at start')
  -- The agent goes idle, but no event is sent.
  F.find_pane(AGENT).agent_status = 'idle'
  F.agent_of(AGENT).agent_status = 'idle'
  vim.wait(500)
  eq(view().state, 'working', 'unchanged without an event')
  local subs = F.count('events.subscribe')
  press('r')
  wait_until(function()
    return view() and view().state == 'idle'
  end, 5000, 'r brought the state current')
  check(F.count('events.subscribe') > subs, 'a new subscription')
  wait_until(function()
    return noted('Herdr events were missed; re-subscribed', vim.log.levels.WARN) == 1
  end, 2000, 'missed events reported')
  check(herdr_row():find('idle', 1, true), 'the Herdr line counts it idle: ' .. herdr_row())
  -- Review 1 L1: r right after an event is no missed event.
  for _, gap in ipairs({ 0, 20, 60 }) do
    NOTES = {}
    F.flip(AGENT, F.agent_of(AGENT).agent_status == 'idle' and 'done' or 'idle')
    vim.wait(gap)
    press('r')
    vim.wait(1500)
    eq(noted('Herdr events were missed'), 0, 'no false warning, r ' .. gap .. ' ms after an event')
  end
end)

test('S9: the watch moves down to the registry folder as folders appear', function()
  -- A fresh install: no registry folder, and SpecForge's state folder
  -- appears first (Review 1 L2).
  vim.g.specforge = { watch = false }
  vim.fn.mkdir(vim.fn.stdpath('state'), 'p') -- Neovim's own state folder exists
  open_dashboard()
  local W = registry._watch_state
  check(W.handle ~= nil, 'watching an ancestor')
  vim.fn.mkdir(vim.fn.stdpath('state') .. '/specforge/judge', 'p')
  vim.wait(1500)
  other_tab(string.format('assert(registry.add(%q))', A))
  wait_until(function()
    return S.members[A]
  end, 5000, 'the first registration seen')
  wait_until(function()
    return W.target == registry.dir()
  end, 3000, 'the watch is on the registry folder: ' .. tostring(W.target))
  other_tab(string.format('assert(registry.add(%q))', B))
  wait_until(function()
    return S.members[B]
  end, 5000, 'a later registration seen too')
end)

T.report()
