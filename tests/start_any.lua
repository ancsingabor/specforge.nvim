-- Headless acceptance runner for Feature 017 (starting work on any
-- feature).
--   nvim --headless --clean -l tests/start_any.lua
--   SF_REPEAT=10 nvim --headless --clean -l tests/start_any.lua   (T1, T7 and its second A, 10 times each)
-- Cases T1–T10 of specs/017-start-work-on-any-feature/quickstart.md. Uses
-- isolated editor state (every XDG_* folder points at a temporary folder),
-- scratch git repositories whose worktrees are made with plain
-- `git worktree add`, and the scripted fake Herdr server of
-- tests/support.lua. The "other tab" of T3b is a child
-- `nvim --headless --clean -l` with the same state folder. The real Herdr
-- and the maintainer's state are never reached. Exits nonzero on any
-- failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfa-XXXXXX')))
-- Isolation (constitution V), before any SpecForge module loads.
vim.env.HERDR_SOCKET_PATH = TMP .. '/herdr.sock'
vim.env.HERDR_PANE_ID = nil
vim.env.XDG_STATE_HOME = TMP .. '/state'
vim.env.XDG_CONFIG_HOME = TMP .. '/config'
vim.env.XDG_DATA_HOME = TMP .. '/data'
vim.env.XDG_CACHE_HOME = TMP .. '/cache'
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
workspaces.AGENT_RETRY_MS = 20
local S, SEP = T.S, T.SEP
local check, eq, wait_until, test = T.check, T.eq, T.wait_until, T.test
local fake_herdr, write, git, make_checkout, register = T.fake_herdr, T.write, T.git, T.make_checkout, T.register
local snapshot, pane = T.snapshot, T.pane
local text, has, open_dashboard, goto_row = T.text, T.has, T.open_dashboard, T.goto_row

local REPEAT = math.max(1, tonumber(vim.env.SF_REPEAT or '1') or 1)

---------------------------------------------------------------------------
-- Scripted dialogs (as tests/workspaces.lua)
---------------------------------------------------------------------------

local UI = { queue = {}, prompts = {} }

local function answer(...)
  for _, a in ipairs({ ... }) do
    UI.queue[#UI.queue + 1] = a
  end
end

local function next_answer(kind, opts, items)
  local pending = S.pending
  UI.prompts[#UI.prompts + 1] = { kind = kind, title = opts.prompt, items = items,
    details = pending and vim.deepcopy(pending) or nil }
  local a = table.remove(UI.queue, 1)
  if type(a) == 'function' then
    a = a()
  end
  if a == nil then
    UI.unexpected = (UI.unexpected or '') .. kind .. ': ' .. tostring(opts.prompt) .. '\n'
  end
  return a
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

local function last_prompt()
  return UI.prompts[#UI.prompts]
end

---------------------------------------------------------------------------
-- Fixture (T001)
---------------------------------------------------------------------------

local function sh(dir, ...)
  local r = vim.system({ 'git', '-C', dir, ... }, { text = true }):wait()
  return vim.trim(r.stdout or ''), r.code
end

--- A plain-git worktree of P at <P>.worktrees/<name> on a new branch.
local function add_worktree(P, name, branch)
  local path = P .. '.worktrees/' .. name
  git(P, 'worktree', 'add', '-q', '-b', branch, path)
  return uv.fs_realpath(path)
end

--- The scratch Spec Kit repository `proj` (main with specs/001-base),
--- registered, and its plain-git worktrees: proj-002 on 002-alpha, proj-003
--- on 003-beta, proj-misc on misc, and proj-gone (on 009-gone) whose folder
--- was deleted, so Git marks it prunable.
local function make_proj()
  local P = make_checkout('proj', { features = { '001-base' } })
  write(P .. '/.specify/.gitignore', 'feature.json\n')
  git(P, 'add', '.')
  git(P, 'commit', '-q', '-m', 'ignore feature.json')
  register(P)
  local W = {
    ['002'] = add_worktree(P, 'proj-002', '002-alpha'),
    ['003'] = add_worktree(P, 'proj-003', '003-beta'),
    misc = add_worktree(P, 'proj-misc', 'misc'),
  }
  -- Spec Kit's current feature agrees with the branch: still one feature.
  write(W['003'] .. '/.specify/feature.json', '{"feature_directory":"specs/003-beta"}\n')
  local gone = add_worktree(P, 'proj-gone', '009-gone')
  vim.fn.delete(gone, 'rf')
  W.gone = gone
  return P, W
end

local F
local NOTES = {}
vim.notify = function(msg, level)
  NOTES[#NOTES + 1] = { msg = tostring(msg), level = level }
end

local function noted(s)
  for _, n in ipairs(NOTES) do
    if n.msg:find(s, 1, true) then
      return n.msg
    end
  end
  return nil
end

local function unreg_ids()
  local out = {}
  for _, row in pairs(S.rows) do
    if row.kind == 'unregistered' then
      out[#out + 1] = row.path
    end
  end
  table.sort(out)
  return out
end

local function row_of(id)
  for _, row in pairs(S.rows) do
    if row.id == id then
      return row
    end
  end
end

--- Open the dashboard on `proj`, with the fake server live unless
--- opts.no_herdr, and wait until the dimmed rows were read.
local function setup(opts)
  opts = opts or {}
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  NOTES = {}
  vim.g.specforge = { worktree_dir = T.TMP .. '/wt', agent = opts.agent }
  local P, W = make_proj()
  for _, k in ipairs(opts.register or {}) do
    register(W[k])
  end
  F = fake_herdr({ snapshot = snapshot({}) })
  if not opts.no_herdr then
    F.start()
  end
  if opts.before_open then
    opts.before_open(P, W)
  end
  open_dashboard()
  wait_until(function()
    return S.repos[P] and not S.repos[P].error and S.unregistered[P] ~= nil
      and (opts.no_herdr or (S.herdr and S.herdr.status == 'live'))
  end, 5000, 'Git and dimmed rows read\n' .. text())
  S.expanded['p:' .. P] = true
  for _, k in ipairs(opts.register or {}) do
    S.expanded['p:' .. W[k]] = true
  end
  dashboard._render()
  return P, W
end

--- Run a dashboard key function on a row and wait until it reports back.
local function key(fn, row_id)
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
  check(not UI.unexpected, 'unexpected dialog: ' .. tostring(UI.unexpected))
  eq(#UI.queue, 0, 'every scripted answer was used')
  return out
end

local function records()
  local out = {}
  local f = io.open(workspaces.log_path(), 'r')
  if not f then
    return out
  end
  for l in f:lines() do
    out[#out + 1] = vim.json.decode(l)
  end
  f:close()
  return out
end

local function registry_files()
  local n = 0
  for name in vim.fs.dir(registry.dir()) do
    n = n + (name:match('%.json$') and 1 or 0)
  end
  return n
end

local function mark()
  return #F.requests
end

local function sent_since(m, filter)
  local out = {}
  for i = m + 1, #F.requests do
    local r = F.requests[i]
    if not filter or filter(r) then
      out[#out + 1] = r
    end
  end
  return out
end

local function actions_since(m)
  return vim.tbl_map(function(r)
    return r.method
  end, sent_since(m, function(r)
    return F.actions[r.method] ~= nil
  end))
end

local function action_params(m, method)
  for _, r in ipairs(sent_since(m)) do
    if r.method == method then
      return r.params
    end
  end
end

local function ws_of(path)
  for _, w in ipairs(F.snapshot.workspaces) do
    if type(w.worktree) == 'table' and (uv.fs_realpath(w.worktree.checkout_path) or '') == path then
      return w
    end
  end
end

local function frow(path, id)
  return 'f:' .. path .. SEP .. id
end

---------------------------------------------------------------------------
-- US1: see and register unregistered worktrees
---------------------------------------------------------------------------

for i = 1, REPEAT do
  test('T1: dimmed rows for feature worktrees only; listing reads and writes nothing else (' .. i .. ')', function()
    local opened = {}
    local real_open = uv.fs_open
    local P, W
    workspaces._git_calls = {}
    P, W = setup({ before_open = function()
      uv.fs_open = function(path, ...)
        opened[#opened + 1] = path
        return real_open(path, ...)
      end
    end })
    local ok, err = pcall(function()
      wait_until(function()
        return #unreg_ids() == 2
      end, 5000, 'two dimmed rows\n' .. text())
    end)
    uv.fs_open = real_open
    assert(ok, err)
    eq(unreg_ids(), { W['002'], W['003'] }, 'proj-002 and proj-003 only')
    check(has('      proj-002  not registered · 1 feature · [a] add  [D] register all'), 'row text (019)\n' .. text())
    check(has('      proj-003  not registered · 1 feature · [a] add  [D] register all'), 'row text (019)\n' .. text())
    check(not has('proj-misc') and not has('proj-gone'), 'misc and gone not listed\n' .. text())
    -- The dimmed row is styled and has no expand marker.
    local lnum
    for l, row in pairs(S.rows) do
      if row.id == 'u:' .. W['002'] then
        lnum = l
      end
    end
    local marks = vim.api.nvim_buf_get_extmarks(S.buf, require('specforge.ui').NS, { lnum - 1, 0 }, { lnum - 1, -1 },
      { details = true })
    check(#marks > 0 and marks[1][4].hl_group == 'SpecForgeUnregistered', 'dimmed style')
    -- Only the Git calls 010 already makes.
    local allowed = { ['rev-parse'] = true, worktree = true, ['for-each-ref'] = true, ['symbolic-ref'] = true }
    for _, c in ipairs(workspaces._git_calls) do
      check(allowed[c[1]], 'unexpected git call: ' .. table.concat(c, ' '))
    end
    eq(registry_files(), 1, 'no registry record written')
    check(vim.tbl_contains(opened, W['003'] .. '/.specify/feature.json'), 'feature.json read (the spy works)')
    -- No file outside the registry, the state folder, proj and its worktrees.
    local roots = { registry.dir(), vim.env.XDG_STATE_HOME, P .. '/', P .. '.worktrees/' }
    for _, path in ipairs(opened) do
      local inside = path == P
      for _, r in ipairs(roots) do
        inside = inside or path:sub(1, #r) == r
      end
      check(inside, 'opened outside the allowed folders: ' .. path)
      check(not path:find('proj-misc/', 1, true) or path:find('/.specify/', 1, true), 'misc: only .specify: ' .. path)
      check(not path:find('proj-gone', 1, true), 'gone never read: ' .. path)
    end
  end)
end

test('T2: w, A, X, <CR> and x on a dimmed row explain and do nothing', function()
  local P, W = setup({ agent = { kind = 'claude' } })
  wait_until(function()
    return #unreg_ids() == 2
  end, 5000, 'dimmed rows')
  local before_log = #records()
  local m = mark()
  for _, fn in ipairs({ 'open_workspace', 'start_agent', 'close_workspace', 'activate' }) do
    NOTES = {}
    key(fn, 'u:' .. W['002'])
    check(noted("proj-002 is not registered: press a to register it, or D for all of this project's worktrees."),
      fn .. ' explains\n' .. text())
  end
  goto_row('u:' .. W['002'])
  NOTES = {}
  dashboard.remove_selected()
  check(noted('proj-002 is not registered'), 'x explains')
  eq(sent_since(m, function(r)
    return r.method ~= 'session.snapshot' and r.method ~= 'events.subscribe' and r.method ~= 'ping'
  end), {}, 'no Herdr request')
  eq(#records(), before_log, 'no log record')
  eq(registry_files(), 1, 'nothing registered')
  check(not S.expanded['u:' .. W['002']], 'not expanded')
end)

test('T3: a on a dimmed row: decline, then register', function()
  local P, W = setup()
  wait_until(function()
    return #unreg_ids() == 2
  end, 5000, 'dimmed rows')
  answer('Cancel')
  local out = key('register_key', 'u:' .. W['002'])
  eq(out.result, 'cancelled', 'declined')
  eq(last_prompt().title, 'Register ' .. workspaces.home_short(W['002']) .. '?', 'dialog names the path')
  eq(registry_files(), 1, 'no record on decline')
  local r = records()
  eq({ r[#r].action, r[#r].result, r[#r].authorized_by }, { 'register', 'cancelled', 'none' }, 'decline logged')
  answer('Register')
  out = key('register_key', 'u:' .. W['002'])
  eq(out.result, 'ok', 'registered')
  local f = assert(io.open(registry.dir() .. '/' .. registry.key(W['002']) .. '.json'))
  eq(f:read('*a'), vim.json.encode({ schema_version = registry.SCHEMA_VERSION, path = W['002'] }) .. '\n',
    'the record a writes')
  f:close()
  r = records()
  eq({ r[#r].action, r[#r].result, r[#r].authorized_by, r[#r].steps },
    { 'register', 'ok', 'developer: confirmed dialog', { { step = 'register', ok = true } } }, 'one register record')
  check(noted('Registered ' .. W['002'] .. '.'), 'message\n' .. text())
  wait_until(function()
    return row_of('p:' .. W['002']) and row_of('p:' .. W['002']).kind == 'worktree' and not row_of('u:' .. W['002'])
  end, 5000, 'proj-002 is a worktree row\n' .. text())
  check(row_of('u:' .. W['003']), 'proj-003 still dimmed\n' .. text())
end)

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

test('T3b: registered in another tab, the dimmed row becomes a worktree row', function()
  local P, W = setup()
  wait_until(function()
    return row_of('u:' .. W['003']) ~= nil
  end, 5000, 'proj-003 dimmed')
  other_tab(string.format('assert(registry.add(%q))', W['003']))
  wait_until(function()
    S.expanded['p:' .. P] = true
    dashboard._render()
    local r = row_of('p:' .. W['003'])
    return r and r.kind == 'worktree' and not row_of('u:' .. W['003'])
  end, 5000, 'proj-003 a worktree row within 5 s\n' .. text())
end)

test('T4: D registers what it can and names what failed', function()
  local P, W = setup({ register = { '002' } })
  W['004'] = add_worktree(P, 'proj-004', '004-gamma')
  dashboard.refresh()
  wait_until(function()
    S.expanded['p:' .. P] = true
    dashboard._render()
    return vim.deep_equal(unreg_ids(), { W['003'], W['004'] })
  end, 5000, 'proj-003 and proj-004 dimmed\n' .. text())
  answer(function()
    -- After listing, proj-003 stops being a Spec Kit layout.
    vim.fn.delete(W['003'] .. '/.specify', 'rf')
    return 'Register all'
  end)
  local out = key('register_all', 'p:' .. P)
  local p = last_prompt()
  eq(p.title, 'Register 2 worktrees of ' .. vim.fs.basename(P) .. '?', 'one dialog, the count')
  eq(p.items, { 'Register all', 'Cancel' }, 'items')
  eq(vim.list_slice(p.details, 2), { '  ' .. workspaces.home_short(W['003']), '  ' .. workspaces.home_short(W['004']) },
    'each path')
  eq(out.result, 'partial', 'partial')
  eq(out.registered, { W['004'] }, 'proj-004 registered')
  check(registry.has(W['004']) and not registry.has(W['003']), 'registry')
  local r = records()
  eq(r[#r].result, 'partial', 'record partial')
  eq(#r[#r].steps, 2, 'one step per path')
  check(r[#r].steps[1].ok == false and r[#r].steps[1].error:find(W['003'], 1, true), 'failed step names proj-003')
  local msg = noted('Registered 1 of 2 worktrees; FAILED ' .. W['003'] .. ': the .specify directory is missing.')
  check(msg, 'message names it\n' .. vim.inspect(NOTES))
  local _, times = msg:gsub(vim.pesc(W['003']), '')
  eq(times, 1, 'the failed path is named once (Review 1 N2)')
end)

test('T5: D while another action runs is refused', function()
  local P, W = setup()
  wait_until(function()
    return #unreg_ids() == 2
  end, 5000, 'dimmed rows')
  local token = assert(herdr.begin_action('test'))
  answer('Register all')
  local out = key('register_all', 'u:' .. W['003'])
  herdr.end_action(token)
  eq(out.result, 'refused', 'refused')
  check(noted('another action is running'), 'message\n' .. vim.inspect(NOTES))
  eq(registry_files(), 1, 'nothing registered')
end)

---------------------------------------------------------------------------
-- US4: the main checkout's "No features" line
---------------------------------------------------------------------------

test('T6: No features here; N in worktrees below.', function()
  UI.queue, UI.prompts, UI.unexpected = {}, {}, nil
  vim.g.specforge = {}
  local P = make_checkout('proj2', { features = {} })
  register(P)
  local X = add_worktree(P, 'proj2-005', '005-x')
  local Y = add_worktree(P, 'proj2-006', '006-y')
  register(X)
  F = fake_herdr({ snapshot = snapshot({}) })
  F.start()
  open_dashboard()
  S.expanded['p:' .. P] = true
  wait_until(function()
    dashboard._render()
    return has('    No features here; 2 in worktrees below.')
  end, 5000, 'reworded line\n' .. text())
  check(row_of('u:' .. Y), 'proj2-006 dimmed')
  git(P, 'worktree', 'remove', '--force', X)
  git(P, 'worktree', 'remove', '--force', Y)
  dashboard.refresh()
  wait_until(function()
    dashboard._render()
    return has('    No features: no feature folders under specs/.') and not has('in worktrees below')
  end, 5000, 'old line back\n' .. text())
end)

---------------------------------------------------------------------------
-- US2 and US3: A on any feature
---------------------------------------------------------------------------

local CLAUDE = { kind = 'claude' }

for i = 1, REPEAT do
  test('T7: A without a workspace opens it and starts the agent in its first pane; a second A adds a tab (' .. i .. ')',
    function()
      local P, W = setup({ agent = CLAUDE, register = { '002' } })
      local fid = frow(W['002'], '002-alpha')
      local m = mark()
      local before = #records()
      answer('Open and start agent')
      local out = key('start_agent', fid)
      local p = last_prompt()
      eq(p.title, 'Open 002-alpha and start agent claude?', 'one dialog')
      eq(p.details[#p.details], '  Agent     claude in the first pane (nothing typed)', 'agent line')
      eq(out.result, 'ok', 'ok: ' .. workspaces.describe(out))
      eq(actions_since(m), { 'worktree.open', 'workspace.report_metadata', 'agent.start', 'workspace.focus' }, 'requests')
      local ws = assert(ws_of(W['002']), 'workspace')
      eq(action_params(m, 'agent.start').pane_id, ws.workspace_id .. ':p1', 'the root pane')
      eq(#sent_since(m, function(r)
        return r.method:match('^pane%.send') ~= nil
      end), 0, 'nothing typed')
      local r = records()
      eq(#r, before + 1, 'one record')
      eq(r[#r].action, 'start_agent', 'start_agent')
      eq(vim.tbl_map(function(s)
        return { s.step, s.ok }
      end, r[#r].steps), { { 'workspace', true }, { 'label', true }, { 'agent', true }, { 'focus', true } }, 'steps')
      check(noted('Opened 002-alpha and started agent claude in its first pane.'), 'message\n' .. vim.inspect(NOTES))
      -- SC-004: a second A adds a second agent in a new tab.
      m = mark()
      answer('Start agent')
      out = key('start_agent', fid)
      eq(out.result, 'ok', 'second A ok')
      eq(actions_since(m), { 'tab.create', 'agent.start' }, 'new tab, then agent')
      eq(action_params(m, 'agent.start').pane_id, ws.workspace_id .. ':p2', 'the new pane')
      eq(action_params(m, 'agent.start').name, 'claude-002-2', 'a free agent name (claude-002 is taken)')
      check(noted('Started agent claude for 002-alpha in a new tab (first pane not empty: an agent runs there).'),
        'message\n' .. vim.inspect(NOTES))
      local n = 0
      for _, a in ipairs(F.snapshot.agents) do
        n = n + ((a.pane_id or ''):sub(1, #ws.workspace_id + 1) == ws.workspace_id .. ':' and 1 or 0)
      end
      eq(n, 2, 'two agents')
    end)
end

test('T8: the agent fails after the workspace opened; A again uses the idle first pane', function()
  local P, W = setup({ agent = CLAUDE, register = { '002' } })
  local fid = frow(W['002'], '002-alpha')
  F.fail_once('agent.start', 'unsupported_agent_kind')
  answer('Open and start agent')
  local out = key('start_agent', fid)
  eq(out.result, 'partial', 'partial')
  local ws = assert(ws_of(W['002']), 'workspace kept')
  check(noted('Press A again to start the agent (in the first pane if it is idle, otherwise in a new tab)'),
    'message\n' .. vim.inspect(NOTES))
  check(not noted('Press w on the feature'), 'no w hint')
  local m = mark()
  answer('Start agent')
  out = key('start_agent', fid)
  eq(out.result, 'ok', 'second A ok: ' .. workspaces.describe(out))
  eq(actions_since(m), { 'agent.start' }, 'no tab.create')
  eq(action_params(m, 'agent.start').pane_id, ws.workspace_id .. ':p1', 'the first pane')
  eq(out.steps[1], { step = 'first_pane', ok = true }, 'first_pane ok, not skipped')
  check(noted('Started agent claude in the first pane of 002-alpha.'), 'message\n' .. vim.inspect(NOTES))
end)

test('T9: A adds a tab whenever the first pane is not an idle, empty shell', function()
  local P, W = setup({ agent = CLAUDE, register = { '002' } })
  local fid = frow(W['002'], '002-alpha')
  answer('Open')
  key('open_workspace', fid)
  local ws = assert(ws_of(W['002']), 'workspace')
  local first = ws.workspace_id .. ':p1'
  local cases = {
    { 'an agent runs there', function()
      F.find_pane(first).agent = 'codex'
    end, function()
      F.find_pane(first).agent = nil
    end },
    { 'a command is running', function()
      F.fg[first] = 200
    end, function()
      F.fg[first] = nil
    end },
    { 'text is typed at the prompt or the prompt is not recognised', function()
      F.set_screen(first, 'visible', 'user@host proj % git sta')
    end, function()
      F.screens[first] = nil
    end },
    -- Review 1 L1: a half-typed multi-line command (zsh continuation prompt).
    { 'text is typed at the prompt or the prompt is not recognised', function()
      F.set_screen(first, 'visible', 'user@host proj % echo "unfinished\ndquote> ')
    end, function()
      F.screens[first] = nil
    end },
    { 'the running command could not be read', function()
      F.fail_process_info = true
    end, function()
      F.fail_process_info = false
    end },
    { 'the first tab has more than one pane', function()
      local p = pane(ws.workspace_id .. ':p9', ws.workspace_id)
      table.insert(F.snapshot.panes, p)
      for _, t in ipairs(F.snapshot.tabs) do
        if t.tab_id == p.tab_id then
          t.pane_count = 2
        end
      end
    end, function() end },
  }
  for _, c in ipairs(cases) do
    c[2]()
    local m = mark()
    answer('Start agent')
    local out = key('start_agent', fid)
    c[3]()
    eq(out.result, 'ok', c[1] .. ': ' .. workspaces.describe(out))
    eq(actions_since(m), { 'tab.create', 'agent.start' }, c[1] .. ': a tab')
    local tab_pane = nil
    for _, r in ipairs(sent_since(m)) do
      if r.method == 'agent.start' then
        tab_pane = r.params.pane_id
      end
    end
    check(tab_pane ~= first, c[1] .. ': not the first pane')
    for _, r in ipairs(sent_since(m)) do
      if type(r.params) == 'table' and r.params.pane_id == first then
        check(r.method == 'pane.read' or r.method == 'pane.process_info', c[1] .. ': only reads named it: ' .. r.method)
      end
    end
    eq(out.steps[1], { step = 'first_pane', ok = true, skipped = 'first pane not empty: ' .. c[1] }, c[1] .. ': logged')
    local r = records()
    eq(r[#r].steps[1].skipped, 'first pane not empty: ' .. c[1], c[1] .. ': in the log')
  end
end)

test('T11: the workspace closes while the A dialog is open: nothing is created (Review 1 L2)', function()
  local P, W = setup({ agent = CLAUDE, register = { '002' } })
  local fid = frow(W['002'], '002-alpha')
  answer('Open')
  key('open_workspace', fid)
  local ws = assert(ws_of(W['002']), 'workspace')
  local m = mark()
  answer(function()
    -- Closed elsewhere while the dialog is open.
    F.snapshot.workspaces = vim.tbl_filter(function(w)
      return w.workspace_id ~= ws.workspace_id
    end, F.snapshot.workspaces)
    return 'Start agent'
  end)
  local out = key('start_agent', fid)
  eq(out.result, 'refused', 'refused')
  eq(out.reason, 'the workspace was closed; press A again', 'reason')
  eq(actions_since(m), {}, 'nothing created or started')
end)

test('T10: no agent configured, or Herdr absent: A opens nothing', function()
  local P, W = setup({ register = { '002' } })
  local fid = frow(W['002'], '002-alpha')
  local m = mark()
  key('start_agent', fid)
  check(noted('No agent configured'), 'refusal\n' .. vim.inspect(NOTES))
  eq(actions_since(m), {}, 'no action request')
  eq(#F.snapshot.workspaces, 0, 'no workspace')
  dashboard._reset()
  herdr.stop()
  F.stop()
  P, W = setup({ agent = CLAUDE, register = { '002' }, no_herdr = true })
  fid = frow(W['002'], '002-alpha')
  key('start_agent', fid)
  check(noted('Feature workspaces need Herdr'), 'refusal\n' .. vim.inspect(NOTES))
  eq(#F.requests, 0, 'no request')
end)

T.report()
