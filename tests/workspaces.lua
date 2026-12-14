-- Headless acceptance runner for Feature 005 (feature workspaces).
--   nvim --headless --clean -l tests/workspaces.lua
-- Cases W1–W10 of specs/005-feature-workspaces/quickstart.md. Uses
-- isolated editor state, scratch git repositories and the scripted fake
-- Herdr server of tests/support.lua, whose worktree.* handlers run real git
-- in the scratch repository. The real Herdr is never reached.
-- Exits nonzero on any failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfw-XXXXXX')))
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
local registry = require('specforge.registry')
local dashboard = require('specforge.dashboard')
local workspaces = require('specforge.workspaces')
workspaces.AGENT_RETRY_MS = 20 -- the busy-shell retries of findings 3 run fast here
local S, SEP, ALL_REQUESTS = T.S, T.SEP, T.ALL_REQUESTS
local check, eq, wait_until, test = T.check, T.eq, T.wait_until, T.test
local fake_herdr, write, git, make_checkout, register = T.fake_herdr, T.write, T.git, T.make_checkout, T.register
local snapshot, pane = T.snapshot, T.pane
local text, has, open_dashboard, expand_all, goto_row = T.text, T.has, T.open_dashboard, T.expand_all, T.goto_row
local feature_text = T.feature_text

-- W10: mark action boundaries in the same ordered log as the requests the
-- fake server receives.
local begin_action, end_action = herdr.begin_action, herdr.end_action
herdr.begin_action = function(name)
  ALL_REQUESTS[#ALL_REQUESTS + 1] = '<begin>'
  return begin_action(name)
end
herdr.end_action = function(token)
  ALL_REQUESTS[#ALL_REQUESTS + 1] = '<end>'
  return end_action(token)
end

---------------------------------------------------------------------------
-- Scripted dialogs: vim.ui.input / vim.ui.select answer from a queue
---------------------------------------------------------------------------

local ESC = {} -- answer: the developer pressed Escape
local UI = { queue = {}, prompts = {} }

local function answer(...)
  for _, a in ipairs({ ... }) do
    UI.queue[#UI.queue + 1] = a
  end
end

local function next_answer(kind, opts, items)
  -- prompt: everything the developer sees (details at the top of the
  -- dashboard, then the prompt line); title: the prompt line alone.
  local pending = dashboard._state.pending
  local shown = pending and (table.concat(pending, '\n') .. '\n' .. tostring(opts.prompt)) or opts.prompt
  UI.prompts[#UI.prompts + 1] = { kind = kind, prompt = shown, title = opts.prompt, default = opts.default,
    items = items }
  local a = table.remove(UI.queue, 1)
  if type(a) == 'function' then
    a = a() -- answer computed while the prompt is open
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

local function last_prompt(kind)
  for i = #UI.prompts, 1, -1 do
    if UI.prompts[i].kind == kind then
      return UI.prompts[i]
    end
  end
end

---------------------------------------------------------------------------
-- Fixture (T002)
---------------------------------------------------------------------------

local LOGS = {} -- every action record of every case (W10)
local EXPECTED_RECORDS = 0
local CASE = { records = 0 }

--- A scratch repository with specs 001-a, 002-b, 003-reports and 004-d on
--- main, branches 003-reports (no worktree) and 006-later (no spec).
local function make_repo()
  local R = make_checkout('repo', { features = { '001-a', '002-b', '003-reports', '004-d' } })
  write(R .. '/.specify/.gitignore', 'feature.json\n')
  git(R, 'add', '.')
  git(R, 'commit', '-q', '-m', 'ignore feature.json')
  git(R, 'branch', '003-reports')
  git(R, 'branch', '006-later')
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  return R
end

local function sh(dir, ...)
  local r = vim.system({ 'git', '-C', dir, ... }, { text = true }):wait()
  return vim.trim(r.stdout or ''), r.code
end

local function branches(R)
  return (sh(R, 'for-each-ref', '--format=%(refname:short)', 'refs/heads'))
end

--- How many local branches are named exactly `name`.
local function branch_count(R, name)
  local n = 0
  for b in branches(R):gmatch('[^\n]+') do
    n = n + (b == name and 1 or 0)
  end
  return n
end

--- Rows for feature `id` in checkout `path`.
local function feature_rows(path, id)
  local n = 0
  for _, row in pairs(S.rows) do
    n = n + ((row.kind == 'feature' and row.path == path and row.fid == id) and 1 or 0)
  end
  return n
end

--- Main checkout state that must never change (W10).
local function main_guard(R)
  local status, head = sh(R, 'status', '--porcelain'), sh(R, 'rev-parse', 'HEAD')
  local branch = sh(R, 'symbolic-ref', '--short', 'HEAD')
  return function()
    eq(sh(R, 'status', '--porcelain'), status, 'main checkout git status unchanged')
    eq(sh(R, 'rev-parse', 'HEAD'), head, 'main checkout HEAD unchanged')
    eq(sh(R, 'symbolic-ref', '--short', 'HEAD'), branch, 'main checkout branch unchanged')
  end
end

local F

--- A repository, registered; the fake server live; the dashboard open with
--- Git read.
local function setup(opts)
  opts = opts or {}
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  CASE = { records = 0 }
  local R = make_repo()
  register(R)
  F = fake_herdr({ snapshot = snapshot({}), unsupported_kinds = opts.unsupported_kinds })
  F.start()
  open_dashboard()
  wait_until(function()
    return S.herdr and S.herdr.status == 'live' and S.repos[R] and not S.repos[R].error
  end, 5000, 'Herdr live and Git read\n' .. text())
  expand_all()
  return R, main_guard(R)
end

--- Run one dashboard action key on a row and wait until it finishes.
local function key(fn, row_id, counts)
  if row_id then
    goto_row(row_id)
  end
  local done, out = false, nil
  dashboard[fn](function(o)
    done, out = true, o
  end)
  wait_until(function()
    return done
  end, 8000, fn .. '\n' .. text())
  if counts ~= false then
    CASE.records = CASE.records + 1
  end
  check(not UI.unexpected, 'unexpected dialog: ' .. tostring(UI.unexpected))
  eq(#UI.queue, 0, 'every scripted answer was used')
  return out
end

local function frow(path, id)
  return 'f:' .. path .. SEP .. id
end

local function log_lines()
  local f = io.open(workspaces.log_path(), 'r')
  if not f then
    return {}
  end
  local out = {}
  for l in f:lines() do
    out[#out + 1] = vim.json.decode(l)
  end
  f:close()
  return out
end

--- Collect this case's records for W10 and check one line per action.
local function collect()
  local recs = log_lines()
  eq(#recs, CASE.records, 'one action record per action')
  vim.list_extend(LOGS, recs)
  EXPECTED_RECORDS = EXPECTED_RECORDS + CASE.records
end

local function folder_of(R, name)
  return T.TMP .. '/wt/' .. vim.fs.basename(R) .. '/' .. name
end

local function mark()
  return #F.requests
end

--- Action requests since `m`, as method names.
local function actions_since(m)
  local out = {}
  for i = m + 1, #F.requests do
    local r = F.requests[i]
    if F.actions[r.method] then
      out[#out + 1] = r.method
    end
  end
  return out
end

local function action_params(m, method)
  for i = m + 1, #F.requests do
    if F.requests[i].method == method then
      return F.requests[i].params
    end
  end
end

--- Start `short` from the project row with Start (or `choice`).
local function start(R, short, choice)
  answer(short)
  if workspaces.clean_name(short) ~= short then
    answer(workspaces.clean_name(short))
  end
  answer(choice or 'Start')
  return key('new_feature', 'p:' .. R)
end

local function ws_of(path)
  for _, w in ipairs(F.snapshot.workspaces) do
    if type(w.worktree) == 'table' and w.worktree.checkout_path == path then
      return w
    end
  end
end

local function count_ws(path)
  local n = 0
  for _, w in ipairs(F.snapshot.workspaces) do
    n = n + ((type(w.worktree) == 'table' and w.worktree.checkout_path == path) and 1 or 0)
  end
  return n
end

local function refresh()
  local done
  herdr.resync()
  dashboard.refresh(function()
    done = true
  end)
  wait_until(function()
    return done
  end, 5000, 'refresh')
  expand_all()
end

---------------------------------------------------------------------------
-- W8: names (T007)
---------------------------------------------------------------------------

test('W8: unsafe names are cleaned or rejected before any request; shown text is sanitized', function()
  eq(workspaces.clean_name('Export CSV!'), 'export-csv', 'cleaned')
  eq(workspaces.clean_name('../x'), 'x', 'no path parts')
  eq(#workspaces.clean_name(('a'):rep(300)), 40, 'cut to 40')
  eq(workspaces.clean_name('a\1b\27[31mc\n'), 'a-b-31mc', 'control characters removed')
  eq(workspaces.clean_name('!!!'), nil, 'nothing usable')
  check(workspaces.valid_short('export-csv') and not workspaces.valid_short('a--b') and not workspaces.valid_short('-a'),
    'valid_short')
  check(workspaces.valid_name('007-export-csv') and not workspaces.valid_name('007-../x'), 'valid_name')
  local R, guard = setup()
  local m = mark()
  answer('!!!')
  key('new_feature', 'p:' .. R)
  check(has('Name rejected'), 'rejected message\n' .. text())
  eq(actions_since(m), {}, 'no action request for a rejected name')
  -- A hand-set label with an escape sequence is shown sanitized.
  local name = '007-export-csv'
  start(R, 'export-csv')
  local W = folder_of(R, name)
  ws_of(W).tokens = { specforge_feature = '999\27[31m-evil\n' }
  refresh()
  wait_until(function()
    return feature_text(W, name):find('feature tag "999-evil" does not match branch ' .. name, 1, true)
  end, 3000, 'sanitized label\n' .. text())
  check(not text():find('\27', 1, true), 'no escape character shown')
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- US1 (T014)
---------------------------------------------------------------------------

test('W1: n, a short name and Start give one branch, worktree, workspace and label', function()
  local R, guard = setup()
  local before = branches(R)
  local m = mark()
  local out = start(R, 'Export CSV!')
  eq(out.result, 'ok', 'result\n' .. text())
  local p1, p2 = UI.prompts[1], UI.prompts[2]
  eq(p1.prompt, 'Short name: ', 'name prompt')
  eq(p2.default, 'export-csv', 'cleaned name offered')
  local name, W = '007-export-csv', folder_of(R, '007-export-csv')
  local sel = last_prompt('select')
  check(sel.prompt:find('Start feature ' .. name, 1, true) and sel.prompt:find('(new, from main)', 1, true)
    and sel.prompt:find(W, 1, true), 'confirmation shows name, base and folder:\n' .. sel.prompt)
  eq(sel.title, 'Start ' .. name .. ' from main?', 'one short prompt line (finding 2)')
  eq(sel.items, { 'Start', 'Change base…', 'Cancel' }, 'no agent option without configuration')
  eq(actions_since(m), { 'worktree.create', 'workspace.report_metadata', 'workspace.focus' }, 'actions in order')
  eq(action_params(m, 'worktree.create'),
    { cwd = R, branch = name, base = 'main', path = W, label = name, focus = false }, 'worktree.create params')
  local ws = ws_of(W)
  eq(action_params(m, 'workspace.report_metadata'),
    { workspace_id = ws.workspace_id, source = 'specforge', tokens = { specforge_feature = name } }, 'label params')
  eq(action_params(m, 'workspace.focus'), { workspace_id = ws.workspace_id }, 'focus params')
  eq(F.focused, ws.workspace_id, 'focused')
  eq(#vim.split(branches(R), '\n'), #vim.split(before, '\n') + 1, 'exactly one new branch')
  eq(branch_count(R, name), 1, 'the feature branch')
  eq(count_ws(W), 1, 'exactly one workspace')
  eq(vim.json.decode(table.concat(vim.fn.readfile(W .. '/.specify/feature.json'), '\n')),
    { feature_directory = 'specs/' .. name }, 'feature.json')
  eq(sh(W, 'status', '--porcelain'), '', 'feature.json is ignored; the worktree is clean')
  check(registry.has(W), 'worktree registered')
  eq(vim.fn.getreg('"'), '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/' .. name .. ' ', 'next step copied')
  check(has('Started ' .. name .. '. Next step copied'), 'success message')
  wait_until(function()
    expand_all()
    local ft = feature_text(W, name)
    return ft:find(name .. '  not specified yet', 1, true) and ft:find('· complete', 1, true)
  end, 3000, 'reserved row and complete workspace\n' .. text())
  local row = dashboard._current_row()
  check(row and row.path == W, 'cursor in the new worktree entry')
  guard()
  collect()
end)

test('W2: cancelling at the name prompt or the confirmation creates nothing', function()
  local R, guard = setup()
  local before = branches(R)
  local m = mark()
  answer(ESC)
  key('new_feature', 'p:' .. R)
  answer('later-thing', ESC)
  key('new_feature', 'p:' .. R)
  eq(actions_since(m), {}, 'no action request')
  eq(branches(R), before, 'branches unchanged')
  eq(#vim.split(sh(R, 'worktree', 'list'), '\n'), 1, 'worktrees unchanged')
  local recs = log_lines()
  eq({ recs[1].result, recs[2].result }, { 'cancelled', 'cancelled' }, 'cancelled records')
  eq({ recs[1].authorized_by, recs[2].authorized_by }, { 'none', 'none' }, 'authorized by none')
  guard()
  collect()
end)

test('W3: one row with the artifact phase; feature.json and label mismatches; Keep and Replace label', function()
  local R, guard = setup()
  local name = '007-export-csv'
  start(R, 'export-csv')
  local W = folder_of(R, name)
  write(W .. '/specs/' .. name .. '/spec.md', '# Spec\n')
  refresh()
  wait_until(function()
    return feature_text(W, name):find(name .. '  Spec present', 1, true)
  end, 3000, 'artifact phase\n' .. text())
  eq(feature_rows(W, name), 1, 'one row for the feature in the worktree entry')
  check(not has('not specified yet'), 'reserved row replaced')
  write(W .. '/.specify/feature.json', '{"feature_directory":"specs/008-other"}\n')
  refresh()
  wait_until(function()
    return feature_text(W, name):find('⚠ Spec Kit current feature is specs/008-other, not specs/' .. name, 1, true)
  end, 3000, 'feature.json mismatch\n' .. text())
  ws_of(W).tokens = { specforge_feature = '999-other' }
  refresh()
  wait_until(function()
    return feature_text(W, name):find('⚠ feature tag "999-other" does not match branch ' .. name, 1, true)
  end, 3000, 'label mismatch\n' .. text())
  local m = mark()
  answer('Keep tag')
  key('open_workspace', frow(W, name))
  local sel = last_prompt('select')
  eq(sel.items, { 'Keep tag', 'Replace tag', 'Cancel' }, 'label choices, Keep first')
  check(sel.prompt:find('Feature tag "999-other" set by hand (does not match ' .. name .. ')', 1, true), sel.prompt)
  eq(actions_since(m), { 'workspace.focus' }, 'Keep label: focus only')
  eq(ws_of(W).tokens.specforge_feature, '999-other', 'hand-set label kept')
  m = mark()
  answer('Replace tag')
  key('open_workspace', frow(W, name))
  eq(actions_since(m), { 'workspace.report_metadata', 'workspace.focus' }, 'Replace tag')
  eq(ws_of(W).tokens.specforge_feature, name, 'label replaced')
  guard()
  collect()
end)

for _, case in ipairs({
  { method = 'worktree.create', code = 'worktree_create_failed', result = 'failed' },
  { method = 'workspace.report_metadata', code = 'internal', result = 'partial', missing = 'missing: feature tag (press w)',
    first = { 'workspace.report_metadata', 'workspace.focus' } },
  { method = 'workspace.focus', code = 'internal', result = 'partial', first = { 'workspace.focus' } },
}) do
  test('W4: a failed ' .. case.method .. ' is reported; rerunning completes it with no duplicates', function()
    local R, guard = setup()
    local name = '007-export-csv'
    local W = folder_of(R, name)
    F.fail_once(case.method, case.code)
    local out = start(R, 'export-csv')
    eq(out.result, case.result, 'result')
    check(has('FAILED'), 'failure named\n' .. text())
    check(not text():find('second line', 1, true), 'Herdr error cut to one line')
    if case.result == 'failed' then
      eq(branch_count(R, name), 0, 'no branch')
      check(not uv.fs_stat(W), 'no worktree folder')
      eq(count_ws(W), 0, 'no workspace')
      out = start(R, 'export-csv')
      eq(out.result, 'ok', 'rerun completes')
      check(last_prompt('select').prompt:find('Start feature ' .. name, 1, true), 'same number offered again')
    else
      if case.missing then
        wait_until(function()
          expand_all()
          return feature_text(W, name):find(case.missing, 1, true)
        end, 3000, 'missing parts named\n' .. text())
        answer('Open')
      end
      local m = mark()
      key('open_workspace', frow(W, name))
      eq(actions_since(m), case.first, 'first w sends only the missing calls, then focus')
      m = mark()
      key('open_workspace', frow(W, name))
      eq(actions_since(m), { 'workspace.focus' }, 'second w only focuses')
    end
    eq(F.count('worktree.create'), case.result == 'failed' and 2 or 1, 'worktree.create count')
    eq(branch_count(R, name), 1, 'one branch')
    eq(count_ws(W), 1, 'one workspace')
    eq(#vim.split(sh(R, 'worktree', 'list'), '\n'), 2, 'one worktree besides the main checkout')
    guard()
    collect()
  end)
end

---------------------------------------------------------------------------
-- US3 (T017)
---------------------------------------------------------------------------

test('W5: w on a branch without worktree, and on a feature without branch', function()
  local R, guard = setup()
  local before = branches(R)
  local m = mark()
  answer('Open')
  local out = key('open_workspace', frow(R, '003-reports'))
  eq(out.result, 'ok', 'result\n' .. text())
  local W3 = folder_of(R, '003-reports')
  eq(action_params(m, 'worktree.create'),
    { cwd = R, branch = '003-reports', path = W3, label = '003-reports', focus = false }, 'existing branch, no base')
  eq(branches(R), before, 'no branch created')
  eq(actions_since(m), { 'worktree.create', 'workspace.report_metadata', 'workspace.focus' }, 'steps')
  check(registry.has(W3), 'registered')
  check(has('003-reports: done worktree, registered'), 'no branch claimed (finding 6)\n' .. text())
  m = mark()
  answer('Open')
  key('open_workspace', frow(R, '002-b'))
  check(has('002-b: done branch, worktree, registered'), 'new branch named\n' .. text())
  local sel = last_prompt('select')
  check(sel.prompt:find('Branch    002-b (new, from main)', 1, true), sel.prompt)
  eq(sel.items, { 'Open', 'Change base…', 'Cancel' }, 'base can be changed')
  eq(action_params(m, 'worktree.create').base, 'main', 'new branch from the base')
  check(branches(R):find('002-b', 1, true), 'branch created by Herdr')
  -- complete: focus only, no dialog
  m = mark()
  local o = key('open_workspace', frow(R, '002-b'))
  eq(actions_since(m), { 'workspace.focus' }, 'complete feature only focused')
  eq(log_lines()[#log_lines()].authorized_by, 'developer: focus only', 'focus-only record')
  eq(o.result, 'ok', 'ok')
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- US2 (T020)
---------------------------------------------------------------------------

test('W6: agent at start, A later, unsupported kind, none configured', function()
  local R, guard = setup({ unsupported_kinds = { 'nope' } })
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'testagent', args = { '--x' } } }
  local name, W = '007-export-csv', folder_of(R, '007-export-csv')
  local m = mark()
  answer('export-csv')
  answer('Start with agent')
  goto_row('p:' .. R)
  F.busy_starts = 2 -- the new shell is not at its prompt yet (finding 3)
  key('new_feature')
  local sel = last_prompt('select')
  eq(sel.items, { 'Start', 'Start with agent', 'Change base…', 'Cancel' }, 'agent offered')
  check(sel.prompt:find('Agent     testagent', 1, true), sel.prompt)
  local ws = ws_of(W)
  eq(action_params(m, 'agent.start'), { name = 'testagent-007', kind = 'testagent', args = { '--x' },
    pane_id = ws.workspace_id .. ':p1', timeout_ms = 10000 }, 'agent in the root pane')
  eq(actions_since(m), { 'worktree.create', 'workspace.report_metadata', 'agent.start', 'agent.start', 'agent.start',
    'workspace.focus' }, 'order: agent.start retried while the pane is busy')
  m = mark()
  answer('Start agent')
  key('start_agent', frow(W, name))
  eq(actions_since(m), { 'tab.create', 'agent.start' }, 'A: new tab, then agent')
  eq(action_params(m, 'tab.create'), { workspace_id = ws.workspace_id, cwd = W, focus = true }, 'tab in the worktree')
  eq(action_params(m, 'agent.start').pane_id, ws.workspace_id .. ':p2', 'agent in the new pane')
  wait_until(function()
    expand_all()
    return feature_text(W, name):find('Agent testagent (pane ' .. ws.workspace_id .. ':p2)  starting  [by tag]', 1, true)
  end, 3000, 'agent listed as starting by label\n' .. text())
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'nope' } }
  answer('Start agent')
  local out = key('start_agent', frow(W, name))
  eq(out.result, 'partial', 'unsupported kind fails after the new tab')
  check(has("Herdr has no agent kind 'nope'"), 'failure named\n' .. text())
  eq(count_ws(W), 1, 'workspace kept')
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  m = mark()
  key('start_agent', frow(W, name), false)
  check(has("No agent configured: set vim.g.specforge = { agent = { kind = '<Herdr agent kind>' } }"),
    'how to configure (finding 1)\n' .. text())
  eq(actions_since(m), {}, 'nothing sent')
  -- 008 dogfooding: A on a feature without a workspace says so at once, with
  -- no dialog, and the message is also a notification.
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'testagent' } }
  local notes, real = {}, vim.notify
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg, level }
  end
  m = mark()
  key('start_agent', frow(R, '002-b'), false)
  vim.notify = real
  local want = '002-b has no workspace yet: press w to open one, then A to start an agent in it.'
  check(has(want), 'said at once\n' .. text())
  eq(notes, { { want, vim.log.levels.WARN } }, 'notified as a warning')
  eq(actions_since(m), {}, 'nothing sent')
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- US4 (T023)
---------------------------------------------------------------------------

test('W7: X refuses changes and busy agents, removes a clean worktree, keeps the branch; main checkout', function()
  local R, guard = setup()
  local name, W = '007-export-csv', folder_of(R, '007-export-csv')
  start(R, 'export-csv')
  local ws = ws_of(W)
  write(W .. '/notes.txt', 'x\n')
  local m = mark()
  local out = key('close_workspace', frow(W, name))
  eq(out.result, 'refused', 'untracked file')
  check(has('1 changed file: notes.txt'), 'file listed\n' .. text())
  os.remove(W .. '/notes.txt')
  -- A changed tracked file (" M path"): the path keeps its first letter.
  local tracked = vim.fn.systemlist({ 'git', '-C', W, 'ls-files' })[1]
  local orig = table.concat(vim.fn.readfile(W .. '/' .. tracked, 'b'), '\n')
  write(W .. '/' .. tracked, orig .. '\nchanged\n')
  out = key('close_workspace', frow(W, name))
  eq(out.result, 'refused', 'changed tracked file')
  check(has('1 changed file: ' .. tracked), 'tracked file listed whole\n' .. text())
  vim.fn.system({ 'git', '-C', W, 'checkout', '--', tracked })
  table.insert(F.snapshot.panes, pane(ws.workspace_id .. ':p9', ws.workspace_id,
    { agent = 'claude', status = 'blocked', cwd = W }))
  out = key('close_workspace', frow(W, name))
  eq(out.result, 'refused', 'blocked agent')
  check(has('agent claude (pane ' .. ws.workspace_id .. ':p9) is blocked'), 'agent named\n' .. text())
  eq(actions_since(m), {}, 'nothing sent for refusals')
  table.remove(F.snapshot.panes)
  answer('wrong')
  out = key('close_workspace', frow(W, name))
  eq(out.result, 'cancelled', 'wrong name cancels')
  answer(name)
  out = key('close_workspace', frow(W, name))
  eq(out.result, 'ok', 'closed\n' .. text())
  eq(last_prompt('input').title, 'Remove worktree, type: ' .. name .. ' ', 'name to type at the end (finding 7)')
  check(last_prompt('input').prompt:find('the branch is kept', 1, true), 'details shown')
  eq(actions_since(m), { 'worktree.remove' }, 'one remove')
  eq(action_params(m, 'worktree.remove'), { workspace_id = ws.workspace_id }, 'no force key')
  check(not uv.fs_stat(W), 'worktree gone')
  check(branches(R):find(name, 1, true), 'branch kept')
  check(not registry.has(W), 'registry record removed')
  check(uv.fs_stat(R), 'main checkout untouched')
  -- The main checkout's own labelled workspace: never closed, only the
  -- label is removed (Review 1 L3, maintainer decision).
  local main_ws = { workspace_id = 'w77', label = 'repo', tokens = { specforge_feature = '004-d' },
    worktree = { checkout_path = R, repo_root = R, is_linked_worktree = false, repo_key = R, repo_name = 'repo' } }
  table.insert(F.snapshot.workspaces, main_ws)
  refresh()
  m = mark()
  answer('004-d')
  out = key('close_workspace', frow(R, '004-d'))
  eq(out.result, 'ok', 'label removed\n' .. text())
  eq(last_prompt('input').title, 'Remove tag, type: 004-d ', 'label prompt')
  eq(actions_since(m), { 'workspace.report_metadata' }, 'only the label is changed')
  eq(action_params(m, 'workspace.report_metadata').tokens.specforge_feature, vim.NIL, 'null clears the token')
  check(F.find_ws('w77'), 'main checkout workspace still open')
  check(has('Removed the feature tag 004-d from its workspace; the workspace stays open.'), text())
  check(uv.fs_stat(R .. '/specs/004-d/spec.md'), 'main checkout files untouched')
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- Dogfooding findings 3, 4 and 5 (W11)
---------------------------------------------------------------------------

test('W11: a shell that never gets ready; next step copied anyway; x asks first', function()
  local R, guard = setup()
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'testagent' } }
  local name, W = '007-export-csv', folder_of(R, '007-export-csv')
  local ready_ms = workspaces.AGENT_READY_MS
  workspaces.AGENT_READY_MS = 100
  F.busy_starts = 1000
  vim.fn.setreg('"', '')
  local out = start(R, 'export-csv', 'Start with agent')
  workspaces.AGENT_READY_MS = ready_ms
  F.busy_starts = 0
  eq(out.result, 'partial', 'agent step failed after the workspace was made')
  check(has('did not reach a shell prompt within 0 s (agent_pane_busy)'), 'reason named\n' .. text())
  local next_step = '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/' .. name .. ' '
  eq(vim.fn.getreg('"'), next_step, 'next step copied after a partial start (finding 4)')
  check(has('Next step copied (the start did not finish): ' .. next_step), 'next step shown\n' .. text())
  eq(count_ws(W), 1, 'workspace kept')
  -- x on a feature row acts on its project: it asks, and Cancel keeps it (finding 5).
  goto_row(frow(R, '004-d'))
  answer('Cancel')
  dashboard.remove_selected()
  wait_until(function()
    return has('Kept ' .. R .. ' in the registry.')
  end, 3000, 'x cancelled\n' .. text())
  check(registry.has(R), 'still registered')
  check(last_prompt('select').title:find('Remove project ' .. vim.fs.basename(R), 1, true), 'x asks')
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- Feature 008: the start line (U4, U5)
---------------------------------------------------------------------------

workspaces.START_LINE_POLL_MS = 50

--- The row under the dashboard cursor.
local function cursor_row()
  local win = vim.fn.bufwinid(S.buf)
  return S.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

--- The start_line step of the last action record.
local function start_line_step()
  local recs = log_lines()
  for _, st in ipairs(recs[#recs].steps or {}) do
    if st.step == 'start_line' then
      return st
    end
  end
end

local function line_of(name)
  return '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/' .. name .. ' '
end

test('U4: with the claude preset, the start line waits in the new agent\'s input, not submitted', function()
  local R, guard = setup()
  F.after_start = 'idle'
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'claude' } }
  vim.fn.setreg('"', 'untouched')
  local m = mark()
  local out = start(R, 'export-csv', 'Start with agent')
  local name = out.name
  local W = folder_of(R, name)
  local pane_id = ws_of(W).workspace_id .. ':p1'
  eq(out.result, 'ok', 'started\n' .. text())
  local sends = vim.tbl_filter(function(r)
    return r.method == 'pane.send_input'
  end, vim.list_slice(F.requests, m + 1))
  eq(#sends, 1, 'exactly one send')
  eq(sends[1].params, { pane_id = pane_id, text = line_of(name) }, 'the line, to the agent pane, no keys')
  eq(out.start_line.state, 'typed', 'typed')
  local st = start_line_step()
  check(st and st.ok and not st.skipped, 'start_line logged ok: ' .. vim.inspect(st))
  wait_until(function()
    local row = cursor_row()
    return row and row.id == 'g:' .. pane_id
  end, 3000, 'cursor on the agent row\n' .. text())
  check(has("waiting in the agent's input: press f"), 'message names f\n' .. text())
  eq(vim.fn.getreg('"'), 'untouched', 'register not set')
  F.after_start = nil
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  guard()
  collect()
end)

test('U5: no template, turned off, blocked, a failed send: copied with the reason; done types; A types nothing', function()
  local R, guard = setup()
  local function case(cfg, after, why, opts)
    opts = opts or {}
    F.after_start = after
    vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = cfg }
    vim.fn.setreg('"', '')
    if opts.fail_send then
      F.fail_once('pane.send_input', 'pane_not_found')
    end
    local m = mark()
    local out = start(R, opts.short, 'Start with agent')
    local sends = #vim.tbl_filter(function(r)
      return r.method == 'pane.send_input'
    end, vim.list_slice(F.requests, m + 1))
    if opts.typed then
      eq(out.start_line.state, 'typed', why .. ': typed')
      eq(sends, 1, why .. ': one send')
      return out
    end
    eq(out.start_line.state, 'copied', why .. ': copied')
    eq(sends, opts.fail_send and 1 or 0, why .. ': sends (never retried)')
    eq(vim.fn.getreg('"'), line_of(out.name), why .. ': register holds the line')
    check(has('Next step copied (' .. why), why .. ': message gives the reason\n' .. text())
    local st = start_line_step()
    check(st and st.ok and st.skipped and st.skipped:find(why, 1, true), why .. ': logged skipped: ' .. vim.inspect(st))
    return out
  end
  case({ kind = 'generic-x' }, 'idle', 'no start line for this agent', { short = 'u-a' })
  case({ kind = 'claude', start_line = '' }, 'idle', 'start line turned off', { short = 'u-b' })
  case({ kind = 'claude' }, 'blocked', 'the agent was not ready (blocked)', { short = 'u-c' })
  case({ kind = 'claude' }, 'done', 'done: an idle agent in an unfocused pane', { short = 'u-c2', typed = true })
  -- An idle agent showing a menu: not typed, and the refused screen is saved.
  F.idle_screen = F.CLAUDE_TRUST_SCREEN
  local menu = case({ kind = 'claude' }, 'idle', 'the agent is showing a prompt or its input is not empty',
    { short = 'u-c3' })
  F.idle_screen = nil
  local saved = workspaces.start_line_screen_path(menu.name)
  eq(table.concat(vim.fn.readfile(saved), '\n'), F.CLAUDE_TRUST_SCREEN, 'refused screen saved')
  eq(vim.uv.fs_stat(saved).mode % 512, tonumber('600', 8), 'saved screen is private')
  check(start_line_step().skipped:find('screen saved to ' .. saved, 1, true), 'log names the saved screen')
  local out = case({ kind = 'claude' }, 'idle', 'pane_not_found', { short = 'u-d', fail_send = true })
  -- (e) A on an existing feature: nothing typed, nothing copied.
  local W = folder_of(R, out.name)
  vim.fn.setreg('"', 'untouched')
  local m = mark()
  answer('Start agent')
  key('start_agent', frow(W, out.name))
  eq(actions_since(m), { 'tab.create', 'agent.start' }, 'A: no send')
  eq(vim.fn.getreg('"'), 'untouched', 'A: register unchanged')
  -- A start_line with a control character is refused.
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = { kind = 'claude', start_line = 'x\n' } }
  local cfg, why = workspaces.agent_config(R)
  eq(cfg, nil, 'refused')
  eq(why, 'agent start_line must be one line of at most 256 characters', 'reason')
  F.after_start = nil
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- Review 1 (W12)
---------------------------------------------------------------------------

test('W12: lost create reply recovered; n offers to finish; X rechecks after the prompt and lists ignored files; details scrolled into view', function()
  local R, guard = setup()
  local name, W = '007-export-csv', folder_of(R, '007-export-csv')
  -- B1: Herdr makes the worktree, but its reply is an error.
  F.lose_reply_next['worktree.create'] = true
  local out = start(R, 'export-csv')
  eq(out.result, 'failed', 'reply failed')
  check(registry.has(W), 'confirmed folder registered anyway (B1)')
  check(has("the worktree exists although Herdr's reply failed"), 'wording (N3)\n' .. text())
  check(not has('..'), 'no double period\n' .. text())
  -- B1/L4: n with the same short name offers to finish 007, not to start 008.
  answer('export-csv', 'Open ' .. name, 'Open')
  out = key('new_feature', 'p:' .. R)
  eq(out.result, 'ok', 'finished through w\n' .. text())
  local ws = ws_of(W)
  eq(ws.tokens.specforge_feature, name, 'label added by the finishing open')
  check(not branches(R):find('008-export-csv', 1, true), 'no second feature')
  eq(count_ws(W), 1, 'one workspace')
  -- L2: an ignored file is listed; L1: an agent that starts working while
  -- the prompt is open stops the close.
  local f = assert(io.open(R .. '/.git/info/exclude', 'a'))
  f:write('.env\n')
  f:close()
  write(W .. '/.env', 'SECRET=1\n')
  answer(function()
    table.insert(F.snapshot.panes, pane(ws.workspace_id .. ':p9', ws.workspace_id,
      { agent = 'claude', status = 'working', cwd = W }))
    return name
  end)
  local m = mark()
  out = key('close_workspace', frow(W, name))
  eq(out.result, 'refused', 'rechecked after the prompt (L1)')
  check(has('is working (changed while the prompt was open)'), text())
  check(last_prompt('input').prompt:find('Also deleted: 1 git-ignored item: .env', 1, true),
    'ignored file listed (L2)\n' .. last_prompt('input').prompt)
  eq(actions_since(m), {}, 'nothing removed')
  table.remove(F.snapshot.panes)
  -- B3: with the dashboard scrolled down, the details are scrolled into
  -- view while the prompt is open, and the view is restored afterwards.
  vim.o.lines = 12
  local win = vim.fn.bufwinid(S.buf)
  check(vim.api.nvim_buf_line_count(S.buf) > vim.api.nvim_win_get_height(win) + 3, 'dashboard longer than its window')
  goto_row(frow(W, name))
  vim.api.nvim_win_call(win, function()
    vim.fn.winrestview({ topline = vim.api.nvim_buf_line_count(S.buf) - 3 })
  end)
  local before = vim.fn.line('w0', win)
  local top_at_prompt
  answer(function()
    top_at_prompt = vim.fn.line('w0', win)
    return ESC
  end)
  key('close_workspace', frow(W, name))
  eq(top_at_prompt, 1, 'details at the top are visible while the prompt is open (B3)')
  eq(vim.fn.line('w0', win), before, 'view restored')
  eq(dashboard._current_row().id, frow(W, name), 'cursor back on the same feature (Review 2 R1)')
  -- Without scrolling too: w, then Cancel, keeps the cursor on its row.
  goto_row(frow(R, '002-b'))
  answer('Cancel')
  key('open_workspace')
  eq(dashboard._current_row().id, frow(R, '002-b'), 'cursor stays on 002-b after Cancel (Review 2 R1)')
  vim.o.lines = 24
  guard()
  collect()
end)

---------------------------------------------------------------------------
-- Feature 010: the project tree (P1, P5, P2)
---------------------------------------------------------------------------

local layout = require('specforge.layout')

--- Rows of `kind`, as ids, in display order.
local function row_ids(kind)
  local out = {}
  local n = vim.api.nvim_buf_line_count(S.buf)
  for lnum = 1, n do
    local row = S.rows[lnum]
    if row and (not kind or row.kind == kind) then
      out[#out + 1] = row.id
    end
  end
  return out
end

local function line_of_row(id)
  local ls = T.lines()
  for lnum, row in pairs(S.rows) do
    if row.id == id then
      return ls[lnum], row
    end
  end
end

--- Feature ids listed under checkout `path`.
local function listed(path)
  local out = {}
  for _, id in ipairs(row_ids('feature')) do
    local p, f = id:match('^f:(.-)%z(.+)$')
    if p == path then
      out[#out + 1] = f
    end
  end
  table.sort(out)
  return out
end

--- The tree's rows and the features each checkout lists.
local function tree_shape(paths)
  local out = { rows = {} }
  for _, id in ipairs(row_ids()) do
    local _, row = line_of_row(id)
    if row.kind == 'project' or row.kind == 'worktree' or row.kind == 'missing' then
      out.rows[#out.rows + 1] = row.kind .. ' ' .. id
    end
  end
  for _, p in ipairs(paths) do
    out[p] = listed(p)
  end
  return out
end

local function wait_refresh()
  local done
  dashboard.refresh(function()
    done = true
  end)
  wait_until(function()
    return done
  end, 5000, 'refresh')
end

local READ_ONLY_GIT = { ['rev-parse'] = true, worktree = true, ['for-each-ref'] = true, ['symbolic-ref'] = true,
  ['merge-base'] = true, diff = true, ['ls-files'] = true }

--- Git calls since index `from` are the read-only ones (FR-005, SC-004).
local function read_only_since(from)
  for i = from + 1, #workspaces._git_calls do
    local args = workspaces._git_calls[i]
    check(READ_ONLY_GIT[args[1]], 'git ' .. table.concat(args, ' '))
    check(args[1] ~= 'worktree' or args[2] == 'list', 'git ' .. table.concat(args, ' '))
    check(args[1] ~= 'diff' or args[2] == '--numstat', 'git ' .. table.concat(args, ' '))
  end
end

test('P1: worktrees nest under their project with only their own or changed features; same with Herdr; keys act on the right checkout', function()
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  CASE = { records = 0 }
  local R = make_checkout('p1', { features = { '001-a', '002-b', '004-d' } })
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt' }
  local A, B = T.TMP .. '/wt/p1/003-c', T.TMP .. '/wt/p1/b-typo'
  sh(R, 'worktree', 'add', '-q', '-b', '003-c', A)
  sh(R, 'worktree', 'add', '-q', '-b', 'fix-typo', B)
  A, B = uv.fs_realpath(A), uv.fs_realpath(B)
  write(A .. '/specs/003-c/spec.md', '# Spec 003-c\n')
  git(A, 'add', '.')
  git(A, 'commit', '-q', '-m', '003-c')
  write(A .. '/specs/001-a/spec.md', '# Spec 001-a, edited\n') -- uncommitted
  write(A .. '/specs/002-b/notes.md', 'untracked\n')
  local C = T.TMP .. '/p1-clone'
  vim.system({ 'git', 'clone', '-q', R, C }):wait()
  C = uv.fs_realpath(C)
  for _, p in ipairs({ R, A, B, C }) do
    register(p)
  end
  -- Review 1 B1: a committed spec touched without a change (stat-dirty)
  -- must not make the read refresh A's index, nor count as changed.
  local A_INDEX = R .. '/.git/worktrees/003-c/index'
  local future = os.time() + 120
  assert(uv.fs_utime(A .. '/specs/004-d/spec.md', future, future))
  local function index_sha()
    return vim.fn.sha256(table.concat(vim.fn.readfile(A_INDEX, 'b'), '\n'))
  end
  local index_before = index_sha()
  local calls = #workspaces._git_calls
  open_dashboard() -- Herdr stopped
  read_only_since(calls)
  eq(index_sha(), index_before, 'A\'s index unchanged by the read (Review 1 B1)')
  eq(row_ids('project'), { 'p:' .. R, 'p:' .. C }, 'two top-level entries: the main checkout and the clone')
  -- Review 1 S1: while the main checkout's read is pending or failed, it is
  -- still one registered project row, never a "not registered" one.
  local main_read = S.repos[R]
  for _, pending in ipairs({ false, { error = 'Cannot list worktrees' } }) do
    S.repos[R] = pending or nil
    dashboard._render()
    eq(#vim.tbl_filter(function(id)
      return id == 'p:' .. R
    end, row_ids()), 1, 'one row for the main checkout (Review 1 S1)\n' .. text())
    check(not has('not registered'), 'not called unregistered\n' .. text())
  end
  S.repos[R] = main_read
  dashboard._render()
  eq(row_ids('worktree'), {}, 'worktrees hidden while the project is collapsed')
  goto_row('p:' .. R)
  dashboard.activate()
  eq(row_ids('worktree'), { 'p:' .. A, 'p:' .. B }, 'worktrees nested under the main checkout')
  check(line_of_row('p:' .. R):find('▾ ' .. vim.fs.basename(R) .. '  ' .. R .. '  main  observed', 1, true), 'project row: branch\n' .. text())
  check(line_of_row('p:' .. A):find('    ▸ 003-c  003-c  ' .. A .. '  not observed', 1, true), 'worktree A row\n' .. text())
  check(line_of_row('p:' .. B):find('    ▸ b-typo  fix-typo  ' .. B .. '  not observed', 1, true), 'worktree B row\n' .. text())
  S.expanded['p:' .. A], S.expanded['p:' .. B] = true, true
  dashboard._render()
  eq(listed(R), { '001-a', '002-b', '004-d' }, 'the main checkout lists all its features')
  eq(listed(A), { '001-a', '002-b', '003-c' }, 'A: its own feature and the features its branch changed')
  check(line_of_row('f:' .. A .. SEP .. '001-a'):find('· changed on this branch', 1, true), 'uncommitted edit marked')
  check(line_of_row('f:' .. A .. SEP .. '002-b'):find('· changed on this branch', 1, true), 'untracked file marked')
  check(not line_of_row('f:' .. A .. SEP .. '003-c'):find('changed on this branch', 1, true), 'own feature not marked')
  eq(listed(B), {}, 'B lists no feature')
  check(T.project_text(B):find('no feature for this branch', 1, true), 'B says so\n' .. text())
  eq(workspaces.changed_features({ 'specs/001-a/spec.md', 'specs/001-a/x', 'specs/notes.md', 'src/a', 'specs/zz/a' }),
    { '001-a' }, 'changed_features keeps feature folders only')
  local stopped = tree_shape({ R, A, B, C })
  -- With Herdr running, the shape and every list are the same (US1-6).
  dashboard.close()
  F = fake_herdr({ snapshot = snapshot({}) })
  F.start()
  open_dashboard()
  wait_until(function()
    return S.herdr and S.herdr.status == 'live'
  end, 5000, 'live')
  dashboard._render()
  eq(tree_shape({ R, A, B, C }), stopped, 'same tree with Herdr running')
  check(line_of_row('p:' .. A):find('  no workspace · agents: none', 1, true), 'workspace part of the row\n' .. text())
  -- T013: opening a spec from A opens A's copy.
  S.expanded['f:' .. A .. SEP .. '003-c'] = true
  dashboard._render()
  goto_row('a:' .. A .. SEP .. 'specs/003-c/spec.md')
  local opened
  dashboard.activate(function(ok, shown)
    opened = { ok = ok, shown = shown }
  end)
  wait_until(function()
    return opened
  end, 3000, 'opened')
  eq(vim.api.nvim_buf_get_name(opened.shown.buf), A .. '/specs/003-c/spec.md', 'A\'s copy opened')
  -- n on the worktree row starts a feature nested under the project.
  answer('p1x', 'Start')
  local out = key('new_feature', 'p:' .. A)
  eq(out.result, 'ok', 'started\n' .. text())
  local N = folder_of(R, '005-p1x')
  local _, nrow = line_of_row('p:' .. N)
  check(nrow and nrow.kind == 'worktree', 'new worktree nested under the project\n' .. text())
  check(vim.tbl_contains(row_ids('worktree'), 'p:' .. N), 'listed among the worktrees')
  eq(dashboard._current_row().path, N, 'cursor in the new worktree')
  -- x on B's row removes only B.
  answer('Remove')
  goto_row('p:' .. B)
  dashboard.remove_selected()
  wait_until(function()
    return not registry.has(B)
  end, 3000, 'B removed')
  check(registry.has(R) and registry.has(A), 'main checkout and A kept')
  eq(row_ids('project'), { 'p:' .. R, 'p:' .. C }, 'top-level entries unchanged')
  check(vim.tbl_contains(row_ids('worktree'), 'p:' .. A) and not vim.tbl_contains(row_ids('worktree'), 'p:' .. B),
    'A still nested, B gone')
  -- An unregistered main checkout: a synthetic project row (SC-003).
  local R2 = make_checkout('p1b', { features = { '001-z' } })
  local A2 = T.TMP .. '/wt/p1b/002-y'
  sh(R2, 'worktree', 'add', '-q', '-b', '002-y', A2)
  A2 = uv.fs_realpath(A2)
  register(A2)
  dashboard.close()
  open_dashboard()
  local l2, r2 = line_of_row('p:' .. R2)
  check(l2 and l2:find('▸ ' .. vim.fs.basename(R2) .. '  ' .. R2 .. '  main  main checkout not registered (a to register)', 1, true),
    'synthetic row\n' .. text())
  eq({ r2.kind, r2.path, r2.repo_path }, { 'project', nil, A2 }, 'synthetic row: no path, a registered member')
  S.expanded['p:' .. R2] = true
  dashboard._render()
  eq(listed(R2), {}, 'no feature lines of its own')
  -- project_text(nil): the lines under the row without a path (the synthetic row).
  check(not T.project_text(nil):find('Constitution', 1, true), 'no constitution line of its own')
  eq(select(2, line_of_row('p:' .. A2)).kind, 'worktree', 'A2 nested under it')
  goto_row('p:' .. R2)
  dashboard.remove_selected()
  check(has('Select a registered folder to remove.'), 'x refused on the synthetic row\n' .. text())
  check(registry.has(A2), 'nothing removed')
  vim.g.specforge = nil
  collect()
end)

test('P5: a non-Git Spec Kit folder and a sub-project inside a checkout stay flat', function()
  local N = T.TMP .. '/p5-plain'
  write(N .. '/.specify/init-options.json', '{"feature_numbering": "sequential"}\n')
  write(N .. '/.specify/memory/constitution.md', '# Constitution\n')
  write(N .. '/specs/001-x/spec.md', '# Spec\n')
  N = uv.fs_realpath(N)
  local R = make_checkout('p5')
  local SUB = R .. '/tools/sub'
  write(SUB .. '/.specify/init-options.json', '{"feature_numbering": "sequential"}\n')
  write(SUB .. '/.specify/memory/constitution.md', '# Constitution\n')
  write(SUB .. '/specs/001-s/spec.md', '# Spec\n')
  for _, p in ipairs({ N, R, SUB }) do
    register(p)
  end
  open_dashboard()
  eq(row_ids('project'), { 'p:' .. R, 'p:' .. SUB, 'p:' .. N }, 'three top-level entries, nothing nested')
  eq(row_ids('worktree'), {}, 'no worktree rows')
  check(line_of_row('p:' .. N):find('▸ p5-plain  ' .. N .. '  observed ', 1, true)
    and line_of_row('p:' .. N):find(' · Not a Git repository · agents: ', 1, true), 'non-Git row\n' .. text())
  check(line_of_row('p:' .. SUB):find('▸ sub  ' .. SUB .. '  observed ', 1, true), 'sub-project row\n' .. text())
  expand_all()
  eq(listed(SUB), { '001-s' }, 'the sub-project lists its features')
  eq(listed(N), { '001-x' }, 'the non-Git folder lists its features')
end)

test('P6: the cursor starts on the checkout of the working folder; an unregistered folder gets one notice line', function()
  local NOTICE = 'This folder is not a registered Spec Kit project: press a to register it'
  local R = make_checkout('p6', { features = { '001-a' } })
  local W = T.TMP .. '/wt/p6/001-a'
  sh(R, 'worktree', 'add', '-q', '-b', '001-a', W)
  W = uv.fs_realpath(W)
  register(R)
  register(W)
  local home = vim.fn.getcwd()
  local function open_from(dir)
    dashboard.close()
    vim.cmd.cd(dir)
    open_dashboard()
    wait_until(function()
      return S.repos[R] and S.repos[W]
    end, 5000, 'Git read\n' .. text())
    dashboard._render()
    return T.lines()
  end
  local ok, err = pcall(function()
    -- Unregistered folder: one notice line, nothing else changes.
    local outside = open_from(T.TMP)
    local n = 0
    for _, l in ipairs(outside) do
      n = n + (l == NOTICE and 1 or 0)
    end
    eq(n, 1, 'one notice line\n' .. text())
    local inside = open_from(R)
    check(not has(NOTICE), 'no notice inside a registered project\n' .. text())
    -- Observation times may tick over between the two opens.
    local function untimed(ls)
      return vim.tbl_map(function(l)
        return (l:gsub('%d%d:%d%d:%d%d', 'T'))
      end, ls)
    end
    eq(untimed(vim.tbl_filter(function(l)
      return l ~= NOTICE
    end, outside)), untimed(inside), 'apart from the notice, the same lines')
    eq(cursor_row().id, 'p:' .. R, 'the cursor on the main checkout')
    -- Inside a linked worktree (below its root): the cursor on its row,
    -- shown inside its expanded project.
    vim.fn.mkdir(W .. '/specs/001-a', 'p')
    open_from(W .. '/specs')
    wait_until(function()
      return cursor_row() and cursor_row().id == 'p:' .. W
    end, 5000, 'cursor on the worktree row\n' .. text())
    eq(cursor_row().kind, 'worktree', 'a worktree row')
    check(not has(NOTICE), 'no notice inside a worktree')
  end)
  vim.cmd.cd(home)
  assert(ok, err)
end)

test('P2: a missing worktree stays under its project (Git record, then the cache), else top level; x removes only it', function()
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  local R = make_checkout('p2', { features = { '001-a' } })
  local C = T.TMP .. '/wt/p2/002-c'
  sh(R, 'worktree', 'add', '-q', '-b', '002-c', C)
  C = uv.fs_realpath(C)
  register(R)
  register(C)
  -- An agent whose pane stays in C after the folder is deleted (dogfooding 010).
  F = fake_herdr({ snapshot = snapshot({ pane('w1:p1', 'w1', { agent = 'codex', status = 'working', cwd = C }) }) })
  F.start()
  local calls = #workspaces._git_calls
  open_dashboard()
  check(vim.uv.fs_stat(layout.file()), 'layout cache written')
  -- (1) The folder is deleted; Git still records it.
  vim.fn.delete(C, 'rf')
  wait_refresh()
  read_only_since(calls)
  S.expanded['p:' .. R] = true
  dashboard._render()
  local l, row = line_of_row('m:' .. C)
  eq(row and row.kind, 'missing', 'a missing row\n' .. text())
  check(l:find('    ✗ 002-c  002-c  ' .. C .. '  missing — x removes it from SpecForge · Git still lists it: run git worktree prune in '
    .. R .. ' · agents: 1 working', 1, true), 'under the project, with both hints and its agent\n' .. text())
  check(line_of_row('p:' .. R):find('agents: 1 working', 1, true), 'the project row counts it\n' .. text())
  F.stop()
  check(not line_of_row('p:' .. C), 'no row of its own')
  check(not has('UNAVAILABLE'), 'never UNAVAILABLE')
  -- (2) Git's record is pruned: the cache still places it.
  sh(R, 'worktree', 'prune')
  wait_refresh()
  l = line_of_row('m:' .. C)
  check(l:find('    ✗ 002-c  002-c  ' .. C .. '  missing — x removes it from SpecForge', 1, true)
    and not l:find('prune', 1, true), 'placed from the cache, no prune hint\n' .. text())
  -- (3) No cache: top level.
  os.remove(layout.file())
  dashboard.close()
  open_dashboard()
  l = line_of_row('m:' .. C)
  check(l:find('✗ 002-c  branch unknown  ' .. C .. '  missing — x removes it from SpecForge', 1, true) == 1,
    'top level, branch unknown\n' .. text())
  check(not has('UNAVAILABLE'), 'never UNAVAILABLE')
  -- (4) x removes only the registration.
  local wl, br = sh(R, 'worktree', 'list'), branches(R)
  answer('Remove')
  goto_row('m:' .. C)
  dashboard.remove_selected()
  wait_until(function()
    return not registry.has(C)
  end, 3000, 'removed')
  check(registry.has(R), 'main checkout kept')
  eq({ sh(R, 'worktree', 'list'), branches(R) }, { wl, br }, 'Git worktrees and branches unchanged')
  check(not line_of_row('m:' .. C), 'row gone')
end)

---------------------------------------------------------------------------
-- W9, W10 (T024)
---------------------------------------------------------------------------

test('W9: without Herdr, or with an incompatible one, n w A X refuse and create nothing', function()
  local R = make_repo()
  register(R)
  vim.g.specforge.agent = { kind = 'testagent' }
  open_dashboard()
  expand_all()
  wait_until(function()
    return S.herdr and S.herdr.status == 'unavailable'
  end, 5000, 'unavailable')
  for _, fn in ipairs({ 'new_feature', 'open_workspace', 'start_agent', 'close_workspace' }) do
    S.messages = {}
    key(fn, frow(R, '001-a'), false)
    check(has('Feature workspaces need Herdr: Herdr: unavailable'), fn .. '\n' .. text())
  end
  check(feature_text(R, '001-a'):find('Workspace: not observed (Herdr: unavailable', 1, true), 'workspace row\n' .. text())
  dashboard._reset()
  F = fake_herdr({ version = '0.9.3', snapshot = snapshot({}) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return S.herdr and S.herdr.status == 'incompatible'
  end, 5000, 'incompatible')
  for _, fn in ipairs({ 'new_feature', 'open_workspace', 'start_agent', 'close_workspace' }) do
    S.messages = {}
    key(fn, frow(R, '001-a'), false)
    check(has('Feature workspaces need Herdr: Herdr: incompatible'), fn .. '\n' .. text())
  end
  eq(actions_since(0), {}, 'no action request')
  eq(#vim.split(sh(R, 'worktree', 'list'), '\n'), 1, 'no worktree')
  eq(log_lines(), {}, 'nothing logged: no action ran')
end)

test('W10: action methods only inside actions; token required; no fetch/push/branch deletion; log records', function()
  local inside, n_actions = false, 0
  for _, m in ipairs(ALL_REQUESTS) do
    if m == '<begin>' then
      check(not inside, 'nested action')
      inside = true
    elseif m == '<end>' then
      inside = false
    elseif herdr.ACTIONS[m] then
      n_actions = n_actions + 1
      check(inside, 'action method outside an action: ' .. m)
    else
      check(herdr.ALLOWED[m], 'method on neither list: ' .. tostring(m))
    end
  end
  check(n_actions > 20, 'actions were exercised')
  check(not pcall(herdr.act, 'workspace.focus', { workspace_id = 'w1' }, nil, function() end), 'no token raises')
  local stale = herdr.begin_action('x')
  herdr.end_action(stale)
  check(not pcall(herdr.act, 'workspace.focus', { workspace_id = 'w1' }, stale, function() end), 'stale token raises')
  local live = herdr.begin_action('y')
  check(not pcall(herdr.request, 'workspace.focus', {}, function() end), 'request refuses action methods')
  check(not pcall(herdr.act, 'session.snapshot', {}, live, function() end), 'act refuses read methods')
  herdr.end_action(live)
  local banned = { fetch = true, push = true, merge = true, rebase = true, commit = true, checkout = true,
    reset = true, pull = true, add = true, rm = true }
  for _, args in ipairs(workspaces._git_calls) do
    check(not banned[args[1]], 'git ' .. table.concat(args, ' '))
    check(not (args[1] == 'branch' and (vim.tbl_contains(args, '-d') or vim.tbl_contains(args, '-D'))), 'branch deletion')
    check(not (args[1] == 'worktree' and args[2] ~= 'list'), 'SpecForge changed a worktree itself')
  end
  eq(#LOGS, EXPECTED_RECORDS, 'one record per action across the cases')
  local AUTH = { start = 'developer: confirmed dialog', open = 'developer: confirmed dialog',
    start_agent = 'developer: confirmed dialog', close = 'developer: typed name' }
  local FIELDS = { time = true, session = true, action = true, authorized_by = true, project = true, feature = true,
    steps = true, result = true, reason = true }
  for _, r in ipairs(LOGS) do
    for k in pairs(r) do
      check(FIELDS[k], 'unexpected field ' .. k)
    end
    check(r.time:match('^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$'), 'UTC time')
    eq(r.session.herdr_socket, vim.env.HERDR_SOCKET_PATH, 'session socket')
    eq(r.session.nvim_pid, vim.fn.getpid(), 'session pid')
    if r.result == 'cancelled' or r.result == 'refused' then
      eq(r.authorized_by, 'none', 'authorized_by for ' .. r.result)
    elseif r.authorized_by ~= 'developer: focus only' then
      eq(r.authorized_by, AUTH[r.action], 'authorized_by for ' .. r.action)
    end
    check(not vim.json.encode(r):find('agent%-reported'), 'no agent text')
  end
end)

T.report()
