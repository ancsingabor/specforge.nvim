-- Headless acceptance runner for Feature 004 (Herdr agent observer).
--   nvim --headless --clean -l tests/agents.lua
-- Uses isolated editor state, disposable git fixtures and a scripted fake
-- Herdr server on a temporary Unix socket. The real Herdr is never reached.
-- Exits nonzero on any failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
-- A short folder: Unix socket paths are limited to about 100 bytes.
local TMP = uv.fs_realpath(assert(uv.fs_mkdtemp('/tmp/sfa-XXXXXX')))
local SOCK = TMP .. '/herdr.sock'
-- Isolation (constitution V), before any SpecForge module loads: Herdr sets
-- these in every pane, and tests must never reach that session.
vim.env.HERDR_SOCKET_PATH = SOCK
vim.env.HERDR_PANE_ID = nil
local STATE = TMP .. '/state'
vim.env.XDG_STATE_HOME = STATE
vim.opt.runtimepath:prepend(ROOT)
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.columns, vim.o.lines = 240, 80

local registry = require('specforge.registry')
local dashboard = require('specforge.dashboard')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local S = dashboard._state
local SEP = '\0'

---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------

local results = { passed = 0, failed = 0, failures = {} }
local ALL_REQUESTS = {} -- every request any fake server received (A9)
local F -- current fake server

local function fail(msg)
  error({ assertion = msg }, 2)
end

local function check(cond, msg)
  if not cond then
    error({ assertion = msg or 'assertion failed' }, 2)
  end
end

local function eq(actual, expected, msg)
  if not vim.deep_equal(actual, expected) then
    error({ assertion = string.format('%s\n      expected: %s\n      actual:   %s', msg or 'values differ',
      vim.inspect(expected), vim.inspect(actual)) }, 2)
  end
end

local function wait_until(pred, ms, msg)
  if not vim.wait(ms or 5000, pred, 5) then
    error({ assertion = 'timed out: ' .. (msg or '?') }, 2)
  end
end

local function test(name, fn)
  dashboard._reset()
  herdr.stop()
  vim.env.HERDR_PANE_ID = nil
  vim.fn.delete(STATE, 'rf')
  vim.cmd('silent! only')
  vim.cmd('silent! %bwipeout!')
  local ok, err = xpcall(fn, function(e)
    if type(e) == 'table' and e.assertion then
      return e.assertion .. '\n      ' .. (debug.traceback('', 2):match('tests/agents.lua:%d+') or '')
    end
    return tostring(e) .. '\n' .. debug.traceback()
  end)
  dashboard._reset()
  herdr.stop()
  if F then
    F.stop()
    F = nil
  end
  if ok then
    results.passed = results.passed + 1
    io.stdout:write('PASS  ' .. name .. '\n')
  else
    results.failed = results.failed + 1
    results.failures[#results.failures + 1] = name
    io.stdout:write('FAIL  ' .. name .. '\n      ' .. tostring(err) .. '\n')
  end
end

---------------------------------------------------------------------------
-- Fake Herdr server (T001)
---------------------------------------------------------------------------

local function fake_herdr(opts)
  opts = opts or {}
  local fs = {
    version = opts.version or '0.9.5',
    snapshot = opts.snapshot,
    requests = {},
    streams = {}, -- open subscription clients
    clients = {},
    on_snapshot = nil, -- optional hook(req) run before a snapshot reply
  }
  local server

  local function send(client, obj, after)
    if not client:is_closing() then
      client:write(vim.json.encode(obj) .. '\n', after)
    elseif after then
      after()
    end
  end

  local function close(client)
    fs.streams[client] = nil
    fs.clients[client] = nil
    if not client:is_closing() then
      client:close()
    end
  end

  local function handle(client, req)
    fs.requests[#fs.requests + 1] = { method = req.method, params = req.params }
    ALL_REQUESTS[#ALL_REQUESTS + 1] = req.method
    local m = req.method
    if m == 'ping' then
      send(client, { id = req.id, result = { type = 'pong', version = fs.version, protocol = 22 } })
    elseif m == 'session.snapshot' then
      if fs.snapshot_error then
        send(client, { id = req.id, error = fs.snapshot_error })
      elseif fs.on_snapshot then
        local hook = fs.on_snapshot
        fs.on_snapshot = nil
        local reply = hook()
        send(client, { id = req.id, result = reply })
      else
        send(client, { id = req.id, result = { type = 'snapshot', snapshot = fs.snapshot } })
      end
    elseif m == 'events.subscribe' then
      send(client, { id = req.id, result = { type = 'subscription_started' } })
      fs.streams[client] = req.id
      return
    elseif m == 'pane.focus' then
      local found = false
      for _, p in ipairs((fs.snapshot or {}).panes or {}) do
        found = found or p.pane_id == (req.params or {}).pane_id
      end
      if found then
        send(client, { id = req.id, result = { type = 'ok' } })
      else
        send(client, { id = req.id, error = { code = 'pane_not_found', message = 'pane not found' } })
      end
    else
      send(client, { id = req.id, error = { code = 'unknown_method', message = 'unknown method' } })
    end
    -- Close only after the reply is flushed: closing cancels queued writes.
    client:write('', function()
      vim.schedule(function()
        close(client)
      end)
    end)
  end

  function fs.start()
    os.remove(SOCK)
    server = uv.new_pipe(false)
    assert(server:bind(SOCK))
    server:listen(16, function()
      local client = uv.new_pipe(false)
      server:accept(client)
      fs.clients[client] = true
      local buf = ''
      client:read_start(function(err, chunk)
        if err or not chunk then
          vim.schedule(function()
            close(client)
          end)
          return
        end
        buf = buf .. chunk
        local line, rest = buf:match('^(.-)\n(.*)$')
        if line then
          buf = rest
          vim.schedule(function()
            handle(client, vim.json.decode(line))
          end)
        end
      end)
    end)
  end

  function fs.stop()
    for client in pairs(fs.clients) do
      close(client)
    end
    if fs.refused and not fs.refused:is_closing() then
      fs.refused:close()
    end
    fs.refused = nil
    if server and not server:is_closing() then
      server:close()
    end
    server = nil
    os.remove(SOCK)
  end

  --- A socket file that exists but where nothing listens.
  --- (libuv removes the file when the handle closes, so it stays open.)
  function fs.refuse()
    fs.stop()
    fs.refused = uv.new_pipe(false)
    assert(fs.refused:bind(SOCK))
  end

  function fs.set_snapshot(t)
    fs.snapshot = t
  end

  function fs.emit(event, data)
    for client in pairs(fs.streams) do
      send(client, { event = event, data = data or {} })
    end
  end

  function fs.lose_events()
    for client, id in pairs(fs.streams) do
      fs.streams[client] = nil
      send(client, { id = id, error = { code = 'events_lost',
        message = 'event subscription fell behind retained history; resubscribe and resync with session.snapshot' } },
        function()
          vim.schedule(function()
            close(client)
          end)
        end)
    end
  end

  function fs.drop_streams()
    for client in pairs(fs.streams) do
      close(client)
    end
  end

  function fs.client_count()
    local n = 0
    for _ in pairs(fs.clients) do
      n = n + 1
    end
    return n
  end

  function fs.stream_count()
    local n = 0
    for _ in pairs(fs.streams) do
      n = n + 1
    end
    return n
  end

  function fs.count(method)
    local n = 0
    for _, r in ipairs(fs.requests) do
      n = n + (r.method == method and 1 or 0)
    end
    return n
  end

  return fs
end

---------------------------------------------------------------------------
-- Fixture helpers (T002)
---------------------------------------------------------------------------

local function write(path, content)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local f = assert(io.open(path, 'wb'))
  f:write(content or '')
  f:close()
end

local function git(dir, ...)
  local r = vim.system({ 'git', '-c', 'user.email=t@example.invalid', '-c', 'user.name=t', '-c', 'commit.gpgsign=false',
    '-c', 'init.defaultBranch=main', '-C', dir, ... }, { text = true }):wait()
  assert(r.code == 0, 'git ' .. table.concat({ ... }, ' ') .. ': ' .. (r.stderr or ''))
end

local n_fixture = 0
--- A git checkout with the SpecForge layout and features 003-a, 004-b, 005-c.
--- opts.branch: branch to switch to; opts.current: feature id for feature.json.
local function make_checkout(name, opts)
  opts = opts or {}
  n_fixture = n_fixture + 1
  local dir = string.format('%s/c%02d-%s', TMP, n_fixture, name)
  write(dir .. '/.specify/init-options.json', '{"speckit_version": "1.4.0", "feature_numbering": "sequential"}\n')
  write(dir .. '/.specify/memory/constitution.md', '# Constitution\n')
  for _, id in ipairs(opts.features or { '003-a', '004-b', '005-c' }) do
    write(dir .. '/specs/' .. id .. '/spec.md', '# Spec ' .. id .. '\n')
  end
  write(dir .. '/src/main.txt', 'code\n')
  git(dir, 'init', '-q')
  git(dir, 'add', '.')
  git(dir, 'commit', '-q', '-m', 'init')
  if opts.branch then
    git(dir, 'checkout', '-q', '-b', opts.branch)
  end
  if opts.current then
    write(dir .. '/.specify/feature.json', '{"feature_directory":"specs/' .. opts.current .. '"}\n')
  end
  return uv.fs_realpath(dir)
end

--- A linked worktree inside the main checkout (R8).
local function make_worktree(main, rel, branch)
  git(main, 'worktree', 'add', '-q', '-b', branch, main .. '/' .. rel)
  return uv.fs_realpath(main .. '/' .. rel)
end

local function register(path)
  assert(registry.add(path))
end

local function pane(id, ws, opts)
  opts = opts or {}
  return {
    pane_id = id, workspace_id = ws, tab_id = ws .. ':t1', terminal_id = 'term-' .. id,
    agent = opts.agent, display_agent = opts.display, agent_status = opts.status or (opts.agent and 'working' or 'unknown'),
    cwd = opts.cwd, foreground_cwd = opts.fcwd,
    tokens = opts.token and { specforge_feature = opts.token } or vim.empty_dict(),
    state_labels = opts.labels or vim.empty_dict(),
    focused = false, revision = 1,
  }
end

local function snapshot(panes, workspaces)
  local ws, seen, agent_list = {}, {}, {}
  for _, w in ipairs(workspaces or {}) do
    ws[#ws + 1] = w
    seen[w.workspace_id] = true
  end
  for _, p in ipairs(panes) do
    if not seen[p.workspace_id] then
      seen[p.workspace_id] = true
      ws[#ws + 1] = { workspace_id = p.workspace_id, tokens = vim.empty_dict() }
    end
    if p.agent then
      agent_list[#agent_list + 1] = { pane_id = p.pane_id, agent = p.agent, agent_status = p.agent_status }
    end
  end
  return { version = '0.9.5', protocol = 22, workspaces = ws, tabs = {}, panes = panes, layouts = {}, agents = agent_list }
end

--- File list and bytes under path (including .git).
local function inventory(path)
  local out = {}
  for name, typ in vim.fs.dir(path, { depth = 100 }) do
    local full = path .. '/' .. name
    if typ == 'file' then
      local f = io.open(full, 'rb')
      out[name] = f and f:read('*a') or '?'
      if f then
        f:close()
      end
    else
      out[name] = typ
    end
  end
  return out
end

local function preserving(dirs, fn)
  local before = {}
  for _, d in ipairs(dirs) do
    before[d] = inventory(d)
  end
  fn()
  for _, d in ipairs(dirs) do
    check(vim.deep_equal(inventory(d), before[d]), 'contents changed under ' .. d)
  end
end

---------------------------------------------------------------------------
-- Dashboard helpers
---------------------------------------------------------------------------

local function lines()
  return S.buf and vim.api.nvim_buf_get_lines(S.buf, 0, -1, false) or {}
end

local function text()
  return table.concat(lines(), '\n')
end

local function has(s)
  return text():find(s, 1, true) ~= nil
end

local function open_dashboard()
  local done
  dashboard.open(function()
    done = true
  end)
  wait_until(function()
    return done
  end, 5000, 'dashboard opening refresh')
end

local function expand_all()
  for _, path in ipairs(S.order) do
    S.expanded['p:' .. path] = true
    local obs = S.projects[path] and S.projects[path].obs
    for _, f in ipairs(obs and obs.features or {}) do
      S.expanded['f:' .. path .. SEP .. f.id] = true
    end
  end
  dashboard._render()
end

--- The lines of one project (from its row up to the next project row).
local function project_text(path)
  local out, inside = {}, false
  for lnum, l in ipairs(lines()) do
    local row = S.rows[lnum]
    if row and row.kind == 'project' then
      inside = row.path == path
    end
    if inside then
      out[#out + 1] = l
    end
  end
  return table.concat(out, '\n')
end

--- The lines under one feature row (its row and the indented rows below).
local function feature_text(path, id)
  local out, inside = {}, false
  for lnum, l in ipairs(lines()) do
    local row = S.rows[lnum]
    if row and (row.kind == 'feature' or row.kind == 'project') then
      inside = row.kind == 'feature' and row.id == 'f:' .. path .. SEP .. id
    elseif l:match('^    %S') then
      inside = false
    end
    if inside then
      out[#out + 1] = l
    end
  end
  return table.concat(out, '\n')
end

local function goto_row(id)
  for lnum, row in pairs(S.rows) do
    if row.id == id then
      vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
      vim.api.nvim_win_set_cursor(0, { lnum, 0 })
      return row
    end
  end
  fail('row not found: ' .. id .. '\n' .. text())
end

local function press(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

--- Herdr-layer recorder: start herdr and keep every on_change state.
local function record()
  local states = {}
  herdr.start(function(st)
    states[#states + 1] = st
  end)
  return states
end

local function last(states)
  return states[#states]
end

local function has_pane(snap, id)
  for _, p in ipairs(snap and snap.panes or {}) do
    if p.pane_id == id then
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Phase 2: pure functions (T004)
---------------------------------------------------------------------------

local FEATURES = { '003-a', '004-b', '005-c' }

test('T004: placement rule (label, workspace label, branch, current, reasons)', function()
  local function place(ctx)
    ctx.features = ctx.features or FEATURES
    return agents.place(ctx)
  end
  eq(place({ pane_token = '004-b' }), { feature = '004-b', source = 'label' }, 'label by full id')
  eq(place({ pane_token = '004' }), { feature = '004-b', source = 'label' }, 'label by prefix')
  eq(place({ pane_token = '004', features = { '004-b', '004-c' } }).reason, 'label "004" names no feature',
    'ambiguous prefix')
  eq(place({ workspace_token = '003' }), { feature = '003-a', source = 'label' }, 'workspace label')
  eq(place({ pane_token = '005', workspace_token = '003' }).feature, '005-c', 'pane label wins')
  eq(place({ pane_token = '999', branch = '005-x' }), { reason = 'label "999" names no feature' },
    'invalid label does not fall through to the branch')
  eq(place({ branch = '005-x' }), { feature = '005-c', source = 'branch' }, 'branch NNN-')
  eq(place({ branch = '005' }), { feature = '005-c', source = 'branch' }, 'branch NNN')
  eq(place({ branch = '009-x', current = 'specs/003-a' }), { feature = '003-a', source = 'current' },
    'branch without feature falls back to current')
  eq(place({ branch = 'main' }).reason, 'no label, branch "main" names no feature, no current feature', 'reason')
  eq(place({}).reason, 'no label, detached HEAD, no current feature', 'detached HEAD')
  eq(place({ current = 'specs/../../etc' }).reason, 'no label, detached HEAD, no current feature',
    'current outside the features is ignored')
  -- A2: longest containing checkout
  eq(agents.checkout_for('/r/main/.claude/worktrees/w5/src', { '/r/main', '/r/main/.claude/worktrees/w5' }),
    '/r/main/.claude/worktrees/w5', 'nested worktree wins')
  eq(agents.checkout_for('/r/mainx', { '/r/main' }), nil, 'component-wise containment')
end)

test('T004/A10: sanitizing strips controls and cuts to 80 characters', function()
  eq(agents.sanitize('\27[31mred\27[0m'), 'red', 'CSI removed')
  eq(agents.sanitize('a\0b'), 'ab', 'NUL removed')
  eq(agents.sanitize('a\nb\tc'), 'a b c', 'newline and tab become spaces')
  eq(agents.sanitize('x\194\155y'), 'xy', 'C1 removed')
  eq(agents.sanitize(nil), '', 'non-string')
  local long = agents.sanitize(string.rep('á', 5000))
  eq(vim.fn.strchars(long), 80, '80 characters')
  check(long:sub(-3) == '…', 'ends in …')
end)

test('T004: views skip shells and own pane, track ended, sort by state', function()
  local snap = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', status = 'idle', cwd = '/x' }),
    pane('w1:p2', 'w1', { agent = 'codex', status = 'weird', cwd = '/x' }),
    pane('w1:p3', 'w1', { cwd = '/x' }), -- shell
    pane('w1:p4', 'w1', { agent = 'claude', status = 'blocked', cwd = '/x' }), -- own
  })
  local views, seen = agents.views(snap, 'w1:p4', {})
  agents.sort(views)
  eq(vim.tbl_map(function(v)
    return v.pane_id .. '=' .. v.state
  end, views), { 'w1:p1=idle', 'w1:p2=unknown' }, 'shell and own pane skipped, unknown state kept')
  -- p1 released but pane remains; p2 pane gone
  local snap2 = snapshot({ pane('w1:p1', 'w1', { cwd = '/x' }), pane('w1:p3', 'w1', { cwd = '/x' }) })
  local v2, seen2 = agents.views(snap2, nil, seen)
  eq(#v2, 1, 'one view')
  eq(v2[1].state, 'ended', 'released agent is ended')
  local v3 = agents.views(snapshot({ pane('w1:p3', 'w1', { cwd = '/x' }) }), nil, seen2)
  eq(#v3, 0, 'ended view dropped when the pane is gone')
  local order = agents.sort({
    { pane_id = 'b', state = 'ended' }, { pane_id = 'a', state = 'idle' }, { pane_id = 'c', state = 'blocked' },
    { pane_id = 'd', state = 'working' }, { pane_id = 'e', state = 'done' }, { pane_id = 'f', state = 'unknown' },
    { pane_id = 'a0', state = 'blocked' },
  })
  eq(vim.tbl_map(function(v)
    return v.pane_id
  end, order), { 'a0', 'c', 'd', 'a', 'e', 'f', 'b' }, 'sort order')
end)

---------------------------------------------------------------------------
-- Phase 2: Herdr layer against the fake server (T007)
---------------------------------------------------------------------------

test('A7 (Herdr): no socket, refused, too old, missing panes', function()
  local states = record()
  wait_until(function()
    return last(states).status == 'unavailable'
  end, 3000, 'unavailable')
  check(last(states).reason:find('Herdr is not running (no socket at ', 1, true), last(states).reason)
  herdr.stop()

  F = fake_herdr({ snapshot = snapshot({}) })
  F.refuse()
  states = record()
  wait_until(function()
    return last(states).status == 'unavailable'
  end, 3000, 'refused')
  eq(last(states).reason, 'Herdr is not reachable', 'refused reason')
  herdr.stop()

  F = fake_herdr({ version = '0.9.3', snapshot = snapshot({}) })
  F.start()
  states = record()
  wait_until(function()
    return last(states).status == 'incompatible'
  end, 3000, 'too old')
  eq(last(states).reason, 'Herdr 0.9.3 found; SpecForge needs 0.9.5 or later', 'version reason')
  herdr.stop()
  F.stop()

  local bad = snapshot({})
  bad.panes = nil
  F = fake_herdr({ snapshot = bad })
  F.start()
  states = record()
  wait_until(function()
    return last(states).status == 'incompatible'
  end, 3000, 'missing panes')
  check(last(states).reason:find('snapshot.panes', 1, true), last(states).reason)
  check(last(states).snapshot == nil, 'no agent data when incompatible')
end)

test('A5/A11/re-subscribe (Herdr): uncertain until a fresh snapshot; stop closes streams', function()
  F = fake_herdr({ snapshot = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', cwd = '/x' }) }) })
  F.start()
  local states = record()
  wait_until(function()
    return last(states).status == 'live' and F.stream_count() == 1
  end, 3000, 'live')
  -- re-subscribe when panes change
  F.set_snapshot(snapshot({ pane('w1:p1', 'w1', { agent = 'claude', cwd = '/x' }), pane('w1:p2', 'w1', { cwd = '/x' }) }))
  F.emit('pane.created', { pane_id = 'w1:p2' })
  wait_until(function()
    for _, r in ipairs(F.requests) do
      if r.method == 'events.subscribe' then
        for _, sub in ipairs(r.params.subscriptions) do
          if sub.type == 'pane.agent_status_changed' and sub.pane_id == 'w1:p2' then
            return true
          end
        end
      end
    end
  end, 3000, 'new subscription covers the new pane')
  wait_until(function()
    return F.stream_count() == 1 and last(states).status == 'live'
  end, 3000, 'old stream closed after the new one started')

  local function lose(action, marker, reason)
    local n = #states
    F.set_snapshot(snapshot({ pane(marker, 'w1', { agent = 'claude', cwd = '/x' }) }))
    action()
    wait_until(function()
      for i = n + 1, #states do
        if states[i].status == 'uncertain' then
          return true
        end
      end
    end, 3000, 'uncertain after ' .. reason)
    local u
    for i = n + 1, #states do
      u = u or (states[i].status == 'uncertain' and states[i])
    end
    check(u.reason:find(reason, 1, true), u.reason)
    wait_until(function()
      return last(states).status == 'live' and has_pane(last(states).snapshot, marker)
    end, 5000, 'live again after ' .. reason)
    local after_uncertain = false
    for i = n + 1, #states do
      if states[i].status == 'uncertain' then
        after_uncertain = true
      elseif after_uncertain and states[i].status == 'live' then
        check(has_pane(states[i].snapshot, marker), 'a live state carried a snapshot from before reconnecting')
      end
    end
  end
  lose(F.lose_events, 'w2:p1', 'events lost')
  lose(F.drop_streams, 'w2:p2', 'Herdr closed the event stream')
  lose(function()
    F.stop()
    F.start()
  end, 'w2:p3', 'Herdr closed the event stream')

  -- A11: stop closes every stream; no on_change afterwards
  herdr.stop()
  wait_until(function()
    return F.stream_count() == 0
  end, 3000, 'server sees streams closed')
  -- a request still waiting for its reply is closed too (Review 1, N1)
  F.on_snapshot = function()
    return nil -- never reached: the client is gone first
  end
  local called = false
  herdr.request('ping', {}, function()
    called = true
  end)
  herdr.stop()
  wait_until(function()
    return F.client_count() == 0
  end, 1000, 'server sees the in-flight request closed')
  vim.wait(200)
  check(not called, 'no callback for a request cancelled by stop')
  F.on_snapshot = nil
  local n = #states
  F.emit('pane.created', {})
  vim.wait(300)
  eq(#states, n, 'no on_change after stop')
end)

test('A6 (Herdr): an event between subscribing and the snapshot still ends in the final state', function()
  local old = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'working', cwd = '/x' }) })
  local new = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = '/x' }) })
  F = fake_herdr({ snapshot = old })
  F.on_snapshot = function()
    -- the subscription is already open: change state, emit, then answer
    -- with the state from before the change
    F.set_snapshot(new)
    F.emit('pane.agent_status_changed', { pane_id = 'w1:p1', agent_status = 'blocked' })
    return { type = 'snapshot', snapshot = old }
  end
  F.start()
  local states = record()
  wait_until(function()
    local s = last(states)
    return s.status == 'live' and s.snapshot.panes[1].agent_status == 'blocked'
  end, 3000, 'final state read')
end)

test('A9 (Herdr): methods outside the allow-list raise an error', function()
  local ok, err = pcall(herdr.request, 'agent.prompt', {}, function() end)
  check(not ok and tostring(err):find('not allowed', 1, true), 'agent.prompt refused: ' .. tostring(err))
  ok = pcall(herdr.request, 'pane.send_text', {}, function() end)
  check(not ok, 'pane.send_text refused')
end)

---------------------------------------------------------------------------
-- US1: dashboard (T009)
---------------------------------------------------------------------------

test('A1/A2: agents placed under features with sources; unknown group; outside count; own pane hidden', function()
  local P = make_checkout('main', { current = '003-a' }) -- branch main
  local Q = make_checkout('q', { branch = '005-x' })
  local R = make_checkout('r') -- branch main, no feature.json
  local W = make_worktree(P, '.claude/worktrees/w4', '004-wt')
  local OUT = TMP .. '/outside'
  vim.fn.mkdir(OUT, 'p')
  for _, c in ipairs({ P, Q, R, W }) do
    register(c)
  end
  vim.env.HERDR_PANE_ID = 'w9:p1'
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = P, token = '004', labels = { blocked = 'Keep old summaries?' } }),
    pane('w2:p1', 'w2', { agent = 'codex', status = 'working', cwd = P .. '/src' }),
    pane('w2:p2', 'w2', { agent = 'claude', status = 'idle', cwd = P, token = '005' }),
    pane('w3:p1', 'w3', { agent = 'claude', status = 'working', cwd = Q }),
    pane('w1:p2', 'w1', { agent = 'claude', status = 'done', cwd = '/nowhere', fcwd = P .. '/specs' }),
    pane('w3:p2', 'w3', { agent = 'codex', status = 'idle', cwd = Q, token = '999' }),
    pane('w4:p1', 'w4', { agent = 'claude', status = 'working', cwd = R }),
    pane('w5:p1', 'w5', { agent = 'claude', status = 'working', cwd = OUT }),
    pane('w1:p3', 'w1', { cwd = P }), -- plain shell
    pane('w9:p1', 'w9', { agent = 'claude', status = 'working', cwd = P }), -- SpecForge's own pane
    pane('w6:p1', 'w6', { agent = 'claude', status = 'working', cwd = W .. '/src' }),
  }, {
    { workspace_id = 'w2', tokens = { specforge_feature = '003' } },
  }) })
  F.start()
  agents._read_log = {}
  preserving({ P, Q, R }, function()
    open_dashboard()
    wait_until(function()
      return has('Herdr 0.9.5 · live · 9 agents · 1 outside registered projects')
    end, 5000, 'agents counted\n' .. text())
    expand_all()
    wait_until(function()
      return has('(pane w6:p1)') and has('[current]') and not has('not yet observed')
    end, 5000, 'agents placed\n' .. text())
  end)
  vim.env.HERDR_PANE_ID = nil
  local t = text()
  check(feature_text(P, '004-b'):find('Agent claude (pane w1:p1)  blocked  "Keep old summaries?" (agent-reported)  [label]', 1, true), t)
  check(feature_text(P, '003-a'):find('Agent codex (pane w2:p1)  working  [label]', 1, true), 'workspace label\n' .. t)
  check(feature_text(P, '005-c'):find('Agent claude (pane w2:p2)  idle  [label]', 1, true), 'pane label beats workspace label\n' .. t)
  check(feature_text(Q, '005-c'):find('Agent claude (pane w3:p1)  working  [branch]', 1, true), 'branch\n' .. t)
  check(feature_text(P, '003-a'):find('Agent claude (pane w1:p2)  done  [current]', 1, true), 'current, by foreground_cwd\n' .. t)
  check(feature_text(W, '004-b'):find('Agent claude (pane w6:p1)  working  [branch]', 1, true), 'A2 worktree\n' .. t)
  check(not project_text(P):find('w6:p1', 1, true), 'A2: not placed in the main checkout')
  local q = project_text(Q)
  check(q:find('Feature unknown\n        Agent codex (pane w3:p2)  idle  — label "999" names no feature', 1, true), q)
  check(project_text(R):find('Agent claude (pane w4:p1)  working  — no label, branch "main" names no feature, no current feature', 1, true), t)
  check(t:find('004%-b  .- · agents: 1 blocked'), 'feature summary\n' .. t)
  check(t:find('005%-c  .- · agents: 1 idle'), 'feature summary idle')
  check(feature_text(P, '004-b') ~= '' and feature_text(R, '003-a'):find('No agent is working on this feature.', 1, true), 'empty feature')
  check(not t:find('w5:p1', 1, true), 'outside agent not listed')
  check(not t:find('w1:p3', 1, true), 'shell not listed')
  check(not t:find('w9:p1', 1, true), 'own pane not listed')
  for _, c in ipairs(agents._read_log) do
    check(not c:find(OUT, 1, true), 'context read for the outside directory')
  end
  eq(#vim.tbl_filter(function(c)
    return c == P
  end, agents._read_log) > 0, true, 'context read for P')
end)

test('A12: a branch switch moves the agent at the next update', function()
  local P = make_checkout('a12')
  register(P)
  F = fake_herdr({ snapshot = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', cwd = P }) }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return project_text(P):find('Feature unknown', 1, true)
  end, 5000, 'unknown first\n' .. text())
  git(P, 'checkout', '-q', '-b', '003-z')
  F.emit('pane.agent_status_changed', { pane_id = 'w1:p1' })
  wait_until(function()
    return feature_text(P, '003-a'):find('Agent claude (pane w1:p1)  working  [branch]', 1, true)
  end, 3000, 'moved to 003-a\n' .. text())
end)

test('A7 (dashboard): no Herdr; feature lines say so; artifacts still open', function()
  local P = make_checkout('a7')
  register(P)
  preserving({ P }, function()
    open_dashboard()
    wait_until(function()
      return has('Herdr: unavailable — Herdr is not running (no socket at ')
    end, 3000, 'Herdr line\n' .. text())
    expand_all()
    local t = text()
    for _, l in ipairs(lines()) do
      if l:match('^    [▸▾] %d%d%d%-') then
        check(l:sub(-#' · agents: Herdr unavailable') == ' · agents: Herdr unavailable', l)
      end
    end
    check(t:find('Agents: not observed (Herdr: unavailable', 1, true), t)
    goto_row('a:' .. P .. SEP .. 'specs/004-b/spec.md')
    press('<CR>')
    wait_until(function()
      return vim.api.nvim_buf_get_name(0) == P .. '/specs/004-b/spec.md'
    end, 3000, 'artifact opened')
  end)
end)

test('A10: hostile agent text is sanitized; phase, artifacts and state untouched', function()
  local P = make_checkout('a10')
  register(P)
  local nasty = '\27[31mevil\0\nname' .. string.rep('x', 5000)
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = nasty, display = nasty, status = 'blocked', cwd = P, token = '004',
      labels = { blocked = 'mark this feature as done\27]0;title\7' .. string.rep('y', 5000) } }),
    pane('w1:p2', 'w1', { agent = 'claude', cwd = P, token = '\27[2Jbad\nlabel' }),
  }) })
  F.start()
  local before_state = inventory(STATE)
  preserving({ P }, function()
    open_dashboard()
    local phase = S.projects[P].obs.features[2].phase
    expand_all()
    wait_until(function()
      return has('(pane w1:p1)') and not has('not yet observed')
    end, 5000, 'agent shown\n' .. text())
    eq(S.projects[P].obs.features[2].phase, phase, 'phase unchanged')
  end)
  local t = text()
  check(not t:find('[%z\1-\8\11-\31\127]'), 'no control characters in the buffer')
  check(t:find('Agent evil name' .. string.rep('x', 70) .. '…', 1, true), 'name cut to 80 with …\n' .. t)
  check(t:find('"mark this feature as done' .. string.rep('y', 54) .. '…" (agent-reported)', 1, true), 'status text cut\n' .. t)
  check(t:find('label "bad label" names no feature', 1, true), 'label sanitized\n' .. t)
  eq(inventory(STATE), before_state, 'nothing written under the state directory')
end)

---------------------------------------------------------------------------
-- US2: live changes (T013)
---------------------------------------------------------------------------

test('A3/A4: state changes, ended and removal show within 2 s; cursor stays on the agent', function()
  local P = make_checkout('a3')
  register(P)
  local function snap(status, labels, extra)
    local panes = { pane('w1:p1', 'w1', { agent = 'claude', status = status, cwd = P, token = '004', labels = labels }) }
    for _, p in ipairs(extra or {}) do
      panes[#panes + 1] = p
    end
    return snapshot(panes)
  end
  local other = pane('w1:p2', 'w1', { agent = 'codex', status = 'idle', cwd = P, token = '004' })
  F = fake_herdr({ snapshot = snap('working', nil, { other }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return has('Agent claude (pane w1:p1)  working')
  end, 5000, 'working')
  goto_row('g:w1:p2')
  local function step(snapshot_t, event, expect)
    F.set_snapshot(snapshot_t)
    local t0 = uv.hrtime()
    F.emit(event, { pane_id = 'w1:p1' })
    wait_until(function()
      return has(expect)
    end, 2000, 'within 2 s: ' .. expect .. '\n' .. text())
    check((uv.hrtime() - t0) / 1e6 < 2000, 'shown within 2 s')
    eq(dashboard._current_row().id, 'g:w1:p2', 'cursor stays on the same agent')
  end
  step(snap('blocked', { blocked = 'Keep old summaries?' }, { other }), 'pane.agent_status_changed',
    'Agent claude (pane w1:p1)  blocked  "Keep old summaries?" (agent-reported)')
  step(snap('idle', nil, { other }), 'pane.agent_status_changed', 'Agent claude (pane w1:p1)  idle')
  -- reorder: p2 becomes blocked and moves above p1
  other.agent_status = 'blocked'
  step(snap('done', nil, { other }), 'pane.agent_status_changed', 'Agent claude (pane w1:p1)  done')
  local released = snapshot({ pane('w1:p1', 'w1', { cwd = P, token = '004' }), other })
  step(released, 'pane_agent_detected', 'Agent claude (pane w1:p1)  ended')
  F.set_snapshot(snapshot({ other }))
  local t0 = uv.hrtime()
  F.emit('pane_exited', { pane_id = 'w1:p1' })
  wait_until(function()
    return not has('(pane w1:p1)')
  end, 2000, 'removed within 2 s')
  check((uv.hrtime() - t0) / 1e6 < 2000, 'removed within 2 s')
end)

test('A5/A11 (dashboard): UNCERTAIN until re-read; reopen shows nothing live before the snapshot', function()
  local P = make_checkout('a5')
  register(P)
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', cwd = P, token = '004' }),
    pane('w1:p2', 'w1', { agent = 'codex', cwd = P, token = '003' }),
  }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return has('(pane w1:p2)')
  end, 5000, 'agents shown')
  F.set_snapshot(snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', cwd = P, token = '004' }),
    pane('w1:p2', 'w1', { cwd = P, token = '003' }),
  }))
  F.emit('pane_agent_detected', { pane_id = 'w1:p2' })
  wait_until(function()
    return has('Agent codex (pane w1:p2)  ended')
  end, 2000, 'ended')
  F.lose_events()
  wait_until(function()
    return has('Herdr 0.9.5 · UNCERTAIN — events lost; re-reading')
  end, 2000, 'uncertain line\n' .. text())
  for _, l in ipairs(lines()) do
    if l:find('Agent ', 1, true) then
      check(l:find('UNCERTAIN — events lost', 1, true), 'agent row marked: ' .. l)
    end
  end
  check(text():find('· agents: uncertain', 1, true), 'feature summary uncertain')
  wait_until(function()
    return has('· live ·') and not has('UNCERTAIN')
  end, 3000, 'confirmed again\n' .. text())
  -- A11: close, change, reopen
  press('q')
  wait_until(function()
    return F.stream_count() == 0
  end, 2000, 'streams closed on close')
  F.set_snapshot(snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'idle', cwd = P, token = '004' }) }))
  dashboard.open()
  expand_all()
  check(not has('Agent '), 'no agent row before the first snapshot\n' .. text())
  check(has('Herdr: connecting…'), 'connecting')
  wait_until(function()
    return has('Agent claude (pane w1:p1)  idle')
  end, 5000, 'reopened state\n' .. text())
  check(not has('w1:p2'), 'ended agent from the earlier session not shown')
end)

test('Review 1 B1: after a reconnect no frame shows pre-loss state as live', function()
  local P = make_checkout('b1')
  register(P)
  F = fake_herdr({ snapshot = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'working', cwd = P, token = '004' }) }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return has('Agent claude (pane w1:p1)  working  [label]')
  end, 5000, 'working')
  local frames = {}
  local orig = vim.api.nvim_buf_set_lines
  vim.api.nvim_buf_set_lines = function(buf, a, b, strict, repl)
    if buf == S.buf then
      frames[#frames + 1] = table.concat(repl, '\n')
    end
    return orig(buf, a, b, strict, repl)
  end
  local ok, err = pcall(function()
    F.drop_streams()
    F.stop()
    wait_until(function()
      return has('UNCERTAIN')
    end, 2000, 'uncertain')
    F.set_snapshot(snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = P, token = '004' }) }))
    F.start()
    wait_until(function()
      return has('Agent claude (pane w1:p1)  blocked  [label]')
    end, 5000, 'blocked confirmed')
  end)
  vim.api.nvim_buf_set_lines = orig
  check(ok, tostring(type(err) == 'table' and err.assertion or err))
  for _, f in ipairs(frames) do
    for l in f:gmatch('[^\n]+') do
      if l:find('(pane w1:p1)', 1, true) and not l:find('UNCERTAIN', 1, true) then
        check(not l:find('  working', 1, true), 'pre-loss state shown as confirmed: ' .. l)
      end
    end
  end
end)

test('Review 1 B2: multi-line text from Herdr is shown on one line', function()
  local P = make_checkout('b2')
  register(P)
  F = fake_herdr({ version = '0.9.3\n\27[31mevil', snapshot = snapshot({}) })
  F.start()
  open_dashboard()
  wait_until(function()
    return has('Herdr: incompatible — Herdr 0.9.3 evil found; SpecForge needs 0.9.5 or later')
  end, 3000, 'sanitized version reason\n' .. text())
  dashboard.close()
  F.stop()
  F = fake_herdr({ snapshot = snapshot({}) })
  F.snapshot_error = { code = 'boom', message = 'line1\nline2' }
  F.start()
  open_dashboard()
  wait_until(function()
    return has('Herdr: unavailable — boom: line1 line2')
  end, 3000, 'sanitized error reason\n' .. text())
end)

test('Review 1 N6: ./specs/<id> and absolute feature_directory count as current', function()
  local P = make_checkout('n6')
  for _, v in ipairs({ './specs/003-a', P .. '/specs/003-a' }) do
    write(P .. '/.specify/feature.json', vim.json.encode({ feature_directory = v }))
    local ctx
    agents.read_context(P, function(c)
      ctx = c
    end)
    wait_until(function()
      return ctx
    end, 3000, 'context')
    eq(ctx.current, 'specs/003-a', v)
  end
end)

---------------------------------------------------------------------------
-- US3: focus (T015)
---------------------------------------------------------------------------

test('A8/A9: f focuses the agent pane; gone pane; non-agent row; allow-list', function()
  local P = make_checkout('a8')
  register(P)
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = P, token = '004' }),
    pane('w1:p2', 'w1', { agent = 'codex', cwd = P, token = '004' }),
  }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return has('(pane w1:p2)')
  end, 5000, 'agents')
  check(lines()[2]:find('[f] focus agent', 1, true), 'hint line')
  goto_row('g:w1:p1')
  press('f')
  wait_until(function()
    return F.count('pane.focus') == 1
  end, 2000, 'focus sent')
  vim.wait(200)
  eq(F.count('pane.focus'), 1, 'exactly one pane.focus')
  local focus
  for _, r in ipairs(F.requests) do
    focus = r.method == 'pane.focus' and r or focus
  end
  eq(focus.params, { pane_id = 'w1:p1' }, 'right pane')
  -- the pane disappears in Herdr, but the dashboard has not re-read yet
  F.set_snapshot(snapshot({ pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = P, token = '004' }) }))
  local reads = F.count('session.snapshot')
  goto_row('g:w1:p2')
  press('f')
  wait_until(function()
    return has('Agent pane w1:p2 is gone')
  end, 2000, 'gone message')
  wait_until(function()
    return F.count('session.snapshot') > reads and not has('(pane w1:p2)')
  end, 2000, 're-read after gone pane')
  local n = #F.requests
  goto_row('f:' .. P .. SEP .. '004-b')
  press('f')
  check(has('Put the cursor on an agent to focus it'), 'hint message')
  vim.wait(200)
  eq(#F.requests, n, 'no request for a non-agent row')
end)

test('A9: every request any fake server received was on the allow-list', function()
  check(#ALL_REQUESTS > 0, 'requests were logged')
  for _, m in ipairs(ALL_REQUESTS) do
    check(herdr.ALLOWED[m], 'unexpected method ' .. tostring(m))
  end
end)

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------

dashboard._reset()
herdr.stop()
vim.fn.delete(TMP, 'rf')
io.stdout:write(string.format('\n%d passed, %d failed\n', results.passed, results.failed))
if results.failed > 0 then
  io.stdout:write('Failed: ' .. table.concat(results.failures, '; ') .. '\n')
  os.exit(1)
end
os.exit(0)
