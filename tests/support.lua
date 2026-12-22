-- Shared code for the headless suites that use the fake Herdr server
-- (tests/agents.lua, tests/workspaces.lua, tests/inbox.lua). Load it with dofile AFTER the
-- test file has set the isolated HERDR_SOCKET_PATH, XDG_STATE_HOME and
-- HERDR_PANE_ID (constitution V); it derives its folders from them:
--   SOCK = $HERDR_SOCKET_PATH, TMP = dirname(SOCK), STATE = $XDG_STATE_HOME.
-- Returns a table of helpers.
local uv = vim.uv

local SOCK = assert(vim.env.HERDR_SOCKET_PATH, 'set HERDR_SOCKET_PATH before loading tests/support.lua')
local TMP = vim.fs.dirname(SOCK)
local STATE = assert(vim.env.XDG_STATE_HOME, 'set XDG_STATE_HOME before loading tests/support.lua')
assert(SOCK:sub(1, 5) == '/tmp/' or SOCK:sub(1, 13) == '/private/tmp/', 'refusing: socket is not a temporary one: ' .. SOCK)
-- Feature 012: herdr-core's socket is found from these; cleared so the
-- dashboard's app-agent read never reaches a real core (constitution V).
-- With them unset the socket would be under the test's XDG_STATE_HOME.
vim.env.HC_SOCKET, vim.env.HC_SESSION, vim.env.XDG_RUNTIME_DIR = nil, nil, nil

local registry = require('specforge.registry')
local dashboard = require('specforge.dashboard')
local herdr = require('specforge.herdr')
local S = dashboard._state
local SEP = '\0'
local pane, snapshot -- forward: fixture helpers used by the fake server

-- Feature 008: a claude agent's screen once it is ready (an empty input
-- box), and its folder-trust menu.
local CLAUDE_READY_SCREEN = table.concat({
  '╭──────────────────────────────╮',
  '│ ✻ Welcome to Claude Code!    │',
  '╰──────────────────────────────╯',
  '',
  '────────────────────────────────',
  '> ',
  '────────────────────────────────',
  '  ? for shortcuts',
}, '\n')
local CLAUDE_TRUST_SCREEN = table.concat({
  '╭──────────────────────────────────────────╮',
  '│ Do you trust the files in this folder?   │',
  '│                                          │',
  '│ ❯ 1. Yes, proceed                        │',
  '│   2. No, exit                            │',
  '╰──────────────────────────────────────────╯',
  '   Enter to confirm · Esc to exit',
}, '\n')
---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------

local results = { passed = 0, failed = 0, failures = {} }
local ALL_REQUESTS = {} -- every request any fake server received (A9)
local FAKES = {} -- fake servers started in the current test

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

local text -- forward (Feature 019: shown on a time-out with SPECFORGE_DEBUG)
local function wait_until(pred, ms, msg)
  if not vim.wait(ms or 5000, pred, 5) then
    if vim.env.SPECFORGE_DEBUG and text then
      io.stdout:write('--- dashboard at the time-out ---\n' .. text() .. '\n')
    end
    error({ assertion = 'timed out: ' .. (msg or '?') }, 2)
  end
end

local function test(name, fn)
  -- SPECFORGE_ONLY=<text> runs only the cases whose name contains it.
  local only = vim.env.SPECFORGE_ONLY
  if only and only ~= '' and not name:find(only, 1, true) then
    return
  end
  dashboard._reset()
  herdr.stop()
  vim.env.HERDR_PANE_ID = nil
  vim.fn.delete(STATE, 'rf')
  vim.cmd('silent! only')
  vim.cmd('silent! %bwipeout!')
  local ok, err = xpcall(fn, function(e)
    if type(e) == 'table' and e.assertion then
      return e.assertion .. '\n      ' .. (debug.traceback('', 2):match('tests/[%w_]+%.lua:%d+') or '')
    end
    return tostring(e) .. '\n' .. debug.traceback()
  end)
  dashboard._reset()
  herdr.stop()
  for _, fk in ipairs(FAKES) do
    fk.stop()
  end
  FAKES = {}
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
  FAKES[#FAKES + 1] = fs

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
    elseif m == 'pane.read' then
      -- Feature 006: scripted screens per pane and source.
      local params = req.params or {}
      local p = fs.find_pane(params.pane_id)
      if not p then
        send(client, { id = req.id, error = { code = 'pane_not_found', message = 'pane not found' } })
      else
        local screens = fs.screens[params.pane_id] or {}
        local source = params.source or 'visible'
        -- Feature 018 (D1): format 'ansi' serves screens.ansi when scripted.
        local text = (params.format == 'ansi' and screens.ansi) or screens[source] or screens.visible
        if text == nil then
          -- Feature 017: a pane without an agent shows an idle shell prompt.
          text = (source == 'visible' and (p.agent == nil or p.agent == vim.NIL)) and 'user@host proj % ' or ''
        end
        if source ~= 'visible' and type(params.lines) == 'number' then
          local all = vim.split(text, '\n', { plain = true })
          text = table.concat(vim.list_slice(all, math.max(1, #all - params.lines + 1)), '\n')
        end
        send(client, { id = req.id, result = { type = 'pane_read', read = {
          pane_id = p.pane_id, workspace_id = p.workspace_id, tab_id = p.tab_id, source = source, format = 'text',
          text = text, revision = 0, truncated = false } } })
      end
    elseif m == 'pane.process_info' then
      -- Feature 017: the shell leads the foreground group unless fs.fg says
      -- otherwise; fs.fail_process_info makes it fail.
      local params = req.params or {}
      local p = fs.find_pane(params.pane_id)
      if not p or fs.fail_process_info then
        send(client, { id = req.id, error = { code = 'pane_not_found', message = 'pane not found' } })
      else
        send(client, { id = req.id, result = { type = 'pane_process_info', process_info = {
          pane_id = p.pane_id, shell_pid = 100, foreground_process_group_id = fs.fg[p.pane_id] or 100,
          foreground_processes = {} } } })
      end
    elseif fs.actions[m] then
      local code = fs.fail_next[m]
      if fs.lose_reply_next[m] then
        -- The action happens, but its reply is an error (Review 1 B1).
        fs.lose_reply_next[m] = nil
        fs.actions[m](req.params or {})
        send(client, { id = req.id, error = { code = 'internal', message = 'reply lost' } })
      elseif code then
        fs.fail_next[m] = nil
        send(client, { id = req.id, error = { code = code, message = 'injected failure\nsecond line' } })
      else
        local res, err = fs.actions[m](req.params or {})
        if err then
          send(client, { id = req.id, error = err })
        else
          send(client, { id = req.id, result = res })
        end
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

  ---------------------------------------------------------------------------
  -- Feature 005 action methods (contracts/herdr.md). worktree.* run real
  -- git in the scratch repository named by params.cwd (or the workspace).
  ---------------------------------------------------------------------------

  ---------------------------------------------------------------------------
  -- Feature 006: pane.read screens and the pane.send_input log
  ---------------------------------------------------------------------------

  fs.screens = opts.screens or {} -- pane_id -> { visible = text, recent = text }
  -- The screen of a newly started agent that becomes idle; nil = an empty input box.
  fs.idle_screen = nil
  fs.CLAUDE_TRUST_SCREEN = CLAUDE_TRUST_SCREEN
  fs.inputs = {} -- pane_id -> list of { text, keys } received through pane.send_input
  fs.input_hooks = {} -- pane_id -> fn(params) run when input arrives

  function fs.set_screen(pane_id, source, text)
    fs.screens[pane_id] = fs.screens[pane_id] or {}
    fs.screens[pane_id][source] = text
  end

  function fs.on_input(pane_id, fn)
    fs.input_hooks[pane_id] = fn
  end

  --- Every pane.send_input received, in order, as { pane_id, text, keys }.
  function fs.all_inputs()
    local out = {}
    for _, r in ipairs(fs.requests) do
      if r.method == 'pane.send_input' then
        out[#out + 1] = r.params
      end
    end
    return out
  end

  -- Herdr's key names (a subset of `herdr api schema`): enough to tell a
  -- known key from an unknown one.
  local HERDR_KEYS = {}
  for _, k in ipairs({ 'Enter', 'Esc', 'Tab', 'BackTab', 'Up', 'Down', 'Left', 'Right', 'Space', 'Backspace',
    'Delete', 'Home', 'End', 'PageUp', 'PageDown', 'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10',
    'F11', 'F12' }) do
    HERDR_KEYS[k] = true
  end

  fs.fail_next = {}
  fs.fg = {} -- Feature 017: pane_id -> foreground process group id (shell_pid is 100)
  fs.fail_process_info = false
  fs.lose_reply_next = {} -- method -> true: run the action, then answer an error
  fs.unsupported_kinds = opts.unsupported_kinds or {}
  fs.busy_starts = 0 -- agent.start answers agent_pane_busy this many times (shell still loading)
  fs.after_start = opts.after_start -- Feature 008: nil keeps a started agent launching
  fs.start_delay_ms = opts.start_delay_ms

  --- The next call of `method` fails with error `code`.
  function fs.fail_once(method, code)
    fs.fail_next[method] = code
  end

  local function snap()
    fs.snapshot = fs.snapshot or snapshot({})
    return fs.snapshot
  end

  local function find_ws(id)
    for i, w in ipairs(snap().workspaces) do
      if w.workspace_id == id then
        return w, i
      end
    end
  end

  local function find_pane(id)
    for _, p in ipairs(snap().panes) do
      if p.pane_id == id then
        return p
      end
    end
  end

  -- Feature 017: snapshot tabs[] kept in step with the panes it creates.
  local function add_tab(ws_id, tab_id)
    local s0 = snap()
    s0.tabs = s0.tabs or {}
    local n = 1
    for _, t in ipairs(s0.tabs) do
      n = n + (t.workspace_id == ws_id and 1 or 0)
    end
    table.insert(s0.tabs, { tab_id = tab_id, workspace_id = ws_id, number = n, label = tostring(n), focused = false,
      pane_count = 1, agent_status = 'unknown' })
  end

  local function drop_tabs(ws_id)
    snap().tabs = vim.tbl_filter(function(t)
      return t.workspace_id ~= ws_id
    end, snap().tabs or {})
  end

  local n_ws = 100
  local function new_workspace(label, cwd, worktree)
    n_ws = n_ws + 1
    local id = 'w' .. n_ws
    local ws = { workspace_id = id, label = label, tokens = vim.empty_dict(), worktree = worktree }
    table.insert(snap().workspaces, ws)
    local p = pane(id .. ':p1', id, { cwd = cwd })
    table.insert(snap().panes, p)
    add_tab(id, p.tab_id)
    return ws, p
  end

  local function sh(args)
    local r = vim.system(args, { text = true }):wait()
    return r.code, vim.trim(r.stdout or ''), vim.trim(r.stderr or '')
  end

  local function wt_info(repo_root, path)
    return { checkout_path = path, repo_root = repo_root, is_linked_worktree = true,
      repo_key = repo_root, repo_name = vim.fs.basename(repo_root) }
  end

  local function ws_result(ws)
    return { workspace_id = ws.workspace_id, label = ws.label, number = 1, focused = false, pane_count = 1,
      tab_count = 1, active_tab_id = ws.workspace_id .. ':t1', agent_status = 'unknown' }
  end

  local function opened(ws, p, path, branch, typ, already)
    local r = { type = typ, workspace = ws_result(ws), tab = { tab_id = ws.workspace_id .. ':t1' },
      root_pane = { pane_id = p.pane_id }, worktree = { path = path, branch = branch, is_bare = false,
        is_detached = false, is_prunable = false, is_linked_worktree = true, label = ws.label } }
    if typ == 'worktree_opened' then
      r.already_open = already or false
    end
    return r
  end

  local function same(a, b)
    return (uv.fs_realpath(a) or a) == (uv.fs_realpath(b) or b)
  end

  fs.actions = {
    ['worktree.create'] = function(params)
      local cwd, branch, path = params.cwd, params.branch, params.path
      local code = sh({ 'git', '-C', cwd, 'rev-parse', '--verify', '-q', 'refs/heads/' .. branch })
      local args
      if code == 0 then
        args = { 'git', '-C', cwd, 'worktree', 'add', '-q', path, branch }
      else
        args = { 'git', '-C', cwd, 'worktree', 'add', '-q', '-b', branch, path, params.base or 'HEAD' }
      end
      local c, _, err = sh(args)
      if c ~= 0 then
        return nil, { code = 'worktree_create_failed', message = err }
      end
      local real = uv.fs_realpath(path) or path
      local ws, p = new_workspace(params.label or branch, real, wt_info(cwd, real))
      return opened(ws, p, real, branch, 'worktree_created')
    end,
    ['worktree.open'] = function(params)
      for _, w in ipairs(snap().workspaces) do
        if type(w.worktree) == 'table' and same(w.worktree.checkout_path, params.path) then
          return opened(w, { pane_id = w.workspace_id .. ':p1' }, w.worktree.checkout_path, nil, 'worktree_opened', true)
        end
      end
      local _, out = sh({ 'git', '-C', params.cwd, 'worktree', 'list', '--porcelain' })
      for line in out:gmatch('[^\n]+') do
        local wpath = line:match('^worktree (.+)$')
        if wpath and same(wpath, params.path) then
          local real = uv.fs_realpath(wpath) or wpath
          local ws, p = new_workspace(params.label or vim.fs.basename(real), real, wt_info(params.cwd, real))
          return opened(ws, p, real, nil, 'worktree_opened', false)
        end
      end
      return nil, { code = 'worktree_not_found', message = 'no worktree at that path' }
    end,
    ['worktree.remove'] = function(params)
      local ws, i = find_ws(params.workspace_id)
      if not ws then
        return nil, { code = 'workspace_not_found', message = 'workspace not found' }
      end
      if type(ws.worktree) ~= 'table' or not ws.worktree.is_linked_worktree then
        return nil, { code = 'not_linked_worktree', message = 'not a linked worktree' }
      end
      local path = ws.worktree.checkout_path
      local _, st = sh({ 'git', '-C', path, 'status', '--porcelain' })
      if st ~= '' and not params.force then
        return nil, { code = 'dirty_worktree_requires_force', message = 'worktree has changes' }
      end
      local c, _, err = sh({ 'git', '-C', ws.worktree.repo_root, 'worktree', 'remove', path })
      if c ~= 0 then
        return nil, { code = 'worktree_remove_failed', message = err }
      end
      table.remove(snap().workspaces, i)
      snap().panes = vim.tbl_filter(function(p)
        return p.workspace_id ~= ws.workspace_id
      end, snap().panes)
      drop_tabs(ws.workspace_id)
      return { type = 'worktree_removed', workspace_id = ws.workspace_id, path = path, forced = false }
    end,
    ['workspace.report_metadata'] = function(params)
      local ws = find_ws(params.workspace_id)
      if not ws then
        return nil, { code = 'workspace_not_found', message = 'workspace not found' }
      end
      local tokens = type(ws.tokens) == 'table' and vim.deepcopy(ws.tokens) or {}
      for k, v in pairs(params.tokens or {}) do
        tokens[k] = v ~= vim.NIL and v or nil
      end
      ws.tokens = next(tokens) and tokens or vim.empty_dict()
      return { type = 'ok' }
    end,
    ['workspace.focus'] = function(params)
      local ws = find_ws(params.workspace_id)
      if not ws then
        return nil, { code = 'workspace_not_found', message = 'workspace not found' }
      end
      fs.focused = ws.workspace_id
      return { type = 'ok' }
    end,
    ['workspace.close'] = function(params)
      local ws, i = find_ws(params.workspace_id)
      if not ws then
        return nil, { code = 'workspace_not_found', message = 'workspace not found' }
      end
      table.remove(snap().workspaces, i)
      snap().panes = vim.tbl_filter(function(p)
        return p.workspace_id ~= ws.workspace_id
      end, snap().panes)
      drop_tabs(ws.workspace_id)
      return { type = 'ok' }
    end,
    ['tab.create'] = function(params)
      local ws = find_ws(params.workspace_id)
      if not ws then
        return nil, { code = 'workspace_not_found', message = 'workspace not found' }
      end
      local n = 1
      for _, p in ipairs(snap().panes) do
        if p.workspace_id == ws.workspace_id then
          n = n + 1
        end
      end
      local p = pane(ws.workspace_id .. ':p' .. n, ws.workspace_id, { cwd = params.cwd })
      p.tab_id = ws.workspace_id .. ':t' .. n
      table.insert(snap().panes, p)
      add_tab(ws.workspace_id, p.tab_id)
      return { type = 'tab_created', tab = { tab_id = p.tab_id }, root_pane = { pane_id = p.pane_id } }
    end,
    ['pane.send_input'] = function(params)
      if not find_pane(params.pane_id) then
        return nil, { code = 'pane_not_found', message = 'pane not found' }
      end
      for _, k in ipairs(params.keys or {}) do
        if not HERDR_KEYS[k] and not (type(k) == 'string' and #k == 1) then
          return nil, { code = 'invalid_key', message = 'unknown key: ' .. tostring(k) }
        end
      end
      fs.inputs[params.pane_id] = fs.inputs[params.pane_id] or {}
      table.insert(fs.inputs[params.pane_id], { text = params.text, keys = params.keys })
      local hook = fs.input_hooks[params.pane_id]
      if hook then
        hook(params)
      end
      return { type = 'ok' }
    end,
    ['agent.start'] = function(params)
      if vim.tbl_contains(fs.unsupported_kinds, params.kind) then
        return nil, { code = 'unsupported_agent_kind', message = 'unsupported agent kind: ' .. tostring(params.kind) }
      end
      local p = find_pane(params.pane_id)
      if not p then
        return nil, { code = 'pane_not_found', message = 'pane not found' }
      end
      -- Herdr agent names are unique (017 dogfooding).
      for _, a in ipairs(snap().agents) do
        if a.name ~= nil and a.name == params.name then
          return nil, { code = 'agent_name_taken', message = 'agent name ' .. tostring(params.name) .. ' is already used' }
        end
      end
      if fs.busy_starts > 0 then
        fs.busy_starts = fs.busy_starts - 1
        return nil, { code = 'agent_pane_busy',
          message = 'agent target pane ' .. p.pane_id .. ' is not an available shell' }
      end
      p.agent, p.agent_status = params.kind, 'unknown'
      table.insert(snap().agents, { pane_id = p.pane_id, agent = params.kind, agent_status = 'unknown',
        launch_pending = true, name = params.name })
      -- Feature 008: after start_delay_ms the agent finishes launching and
      -- reports fs.after_start ('idle', 'done' or 'blocked' with a menu).
      if fs.after_start then
        local state, pane_id = fs.after_start, p.pane_id
        vim.defer_fn(function()
          local ag
          for _, a in ipairs(snap().agents) do
            if a.pane_id == pane_id then
              ag = a
            end
          end
          local q = find_pane(pane_id)
          if not (ag and q) then
            return
          end
          ag.launch_pending, ag.agent_status, q.agent_status = false, state, state
          fs.set_screen(pane_id, 'visible', state == 'blocked' and CLAUDE_TRUST_SCREEN
            or fs.idle_screen or CLAUDE_READY_SCREEN)
        end, fs.start_delay_ms or 300)
      end
      return { type = 'agent_started', agent = { pane_id = p.pane_id, name = params.name, launch_pending = true },
        argv = vim.list_extend({ params.kind }, params.args or {}) }
    end,
  }

  --- Requests for action methods (in order), as {method, params}.
  function fs.actions_sent()
    local out = {}
    for _, r in ipairs(fs.requests) do
      if fs.actions[r.method] then
        out[#out + 1] = r
      end
    end
    return out
  end

  function fs.find_ws(id)
    return find_ws(id)
  end

  function fs.find_pane(id)
    return find_pane(id)
  end

  function fs.count(method)
    local n = 0
    for _, r in ipairs(fs.requests) do
      n = n + (r.method == method and 1 or 0)
    end
    return n
  end

  ---------------------------------------------------------------------------
  -- Feature 007: finished turns and completion_seq (research R2, R12)
  ---------------------------------------------------------------------------

  local function agent_of(id)
    for _, a in ipairs(snap().agents) do
      if a.pane_id == id then
        return a
      end
    end
  end
  fs.agent_of = agent_of

  local function set_state(id, status)
    local p, a = find_pane(id), agent_of(id)
    a.state_change_seq = (a.state_change_seq or 0) + 1
    p.agent_status, a.agent_status = status, status
    return p, a
  end

  --- The agent finishes a turn: state 'idle' or 'done', completion_seq =
  --- the new state_change_seq (or opts.completion_seq; false leaves the
  --- field out), and `screen` painted now or opts.paint_after_ms later.
  function fs.finish(pane_id, state, screen, o)
    o = o or {}
    local _, a = set_state(pane_id, state)
    if o.completion_seq == false then
      a.completion_seq = nil
    elseif o.completion_seq ~= nil then
      a.completion_seq = o.completion_seq
    else
      a.completion_seq = a.state_change_seq
    end
    if screen then
      if o.paint_after_ms then
        vim.defer_fn(function()
          fs.set_screen(pane_id, 'visible', screen)
        end, o.paint_after_ms)
      else
        fs.set_screen(pane_id, 'visible', screen)
      end
    end
    fs.emit('pane.agent_status_changed', { pane_id = pane_id })
  end

  --- The agent starts working: completion_seq becomes null.
  function fs.work(pane_id)
    local _, a = set_state(pane_id, 'working')
    a.completion_seq = vim.NIL
    fs.emit('pane.agent_status_changed', { pane_id = pane_id })
  end

  --- idle <-> done, keeping completion_seq.
  function fs.flip(pane_id, state)
    set_state(pane_id, state)
    fs.emit('pane.agent_status_changed', { pane_id = pane_id })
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

pane = function(id, ws, opts)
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

snapshot = function(panes, workspaces)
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

text = function()
  return table.concat(lines(), '\n')
end

local function has(s)
  return text():find(s, 1, true) ~= nil
end

--- Feature 019 (R4): agent rows no longer show the pane ID; find them by
--- the dashboard's row table. The line of the agent row of `pane_id`, or nil.
local function agent_line(pane_id)
  local ls = lines()
  for lnum, row in pairs(S.rows) do
    if row.kind == 'agent' and row.pane_id == pane_id then
      return ls[lnum]
    end
  end
end

local function shows_pane(pane_id)
  return agent_line(pane_id) ~= nil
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

--- The lines of one checkout (from its project or worktree row up to the
--- next such row; Feature 010 nests worktrees under their project).
local function project_text(path)
  local out, inside = {}, false
  for lnum, l in ipairs(lines()) do
    local row = S.rows[lnum]
    if row and (row.kind == 'project' or row.kind == 'worktree' or row.kind == 'missing') then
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
  local out, inside, indent = {}, false, nil
  for lnum, l in ipairs(lines()) do
    local row = S.rows[lnum]
    local lead = #l:match('^ *')
    if row and (row.kind == 'feature' or row.kind == 'project' or row.kind == 'worktree') then
      inside = row.kind == 'feature' and row.id == 'f:' .. path .. SEP .. id
      indent = lead
    elseif inside and lead <= indent then
      inside = false
    end
    if inside then
      out[#out + 1] = l
    end
  end
  return table.concat(out, '\n')
end

local function goto_row(id)
  -- Feature 010: a worktree's rows are nested under its project row; when
  -- the row is not shown, expand every project row and look once more.
  for attempt = 1, 2 do
    for lnum, row in pairs(S.rows) do
      if row.id == id then
        vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
        vim.api.nvim_win_set_cursor(0, { lnum, 0 })
        return row
      end
    end
    if attempt == 1 then
      for _, row in pairs(S.rows) do
        if row.kind == 'project' then
          S.expanded[row.id] = true
        end
      end
      dashboard._render()
    end
  end
  fail('row not found: ' .. id .. '\n' .. text())
end

local function press(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end


--- Print the summary, clean up and exit (nonzero on any failure).
local function report()
  dashboard._reset()
  herdr.stop()
  vim.fn.delete(TMP, 'rf')
  io.stdout:write(string.format('\n%d passed, %d failed\n', results.passed, results.failed))
  if results.failed > 0 then
    io.stdout:write('Failed: ' .. table.concat(results.failures, '; ') .. '\n')
    os.exit(1)
  end
  os.exit(0)
end

return {
  TMP = TMP, SOCK = SOCK, STATE = STATE, SEP = SEP, S = S,
  ALL_REQUESTS = ALL_REQUESTS,
  fail = fail, check = check, eq = eq, wait_until = wait_until, test = test, report = report,
  fake_herdr = fake_herdr,
  write = write, git = git, make_checkout = make_checkout, make_worktree = make_worktree, register = register,
  pane = pane, snapshot = snapshot, inventory = inventory, preserving = preserving,
  CLAUDE_READY_SCREEN = CLAUDE_READY_SCREEN, CLAUDE_TRUST_SCREEN = CLAUDE_TRUST_SCREEN,
  lines = lines, text = text, has = has, shows_pane = shows_pane, agent_line = agent_line, open_dashboard = open_dashboard, expand_all = expand_all,
  project_text = project_text, feature_text = feature_text, goto_row = goto_row, press = press,
}
