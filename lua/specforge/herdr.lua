-- Herdr integration boundary (Features 004 and 005). The only module that
-- opens Herdr's socket. Read methods (ALLOWED) go through request();
-- action methods (ACTIONS, Feature 005) go only through act(), which needs
-- the token of the action the developer started and confirmed. Every
-- response used is validated, and one connection state is kept per open
-- observer. Agent state comes only from session.snapshot; events only
-- schedule a re-read (see specs/004-herdr-agent-observer/contracts/herdr.md
-- and specs/005-feature-workspaces/contracts/herdr.md). Feature 006 adds
-- pane.read (a read method) and pane.send_input (an action method, used
-- only by the inbox's confirmed answer); see
-- specs/006-inbox/contracts/herdr.md. Feature 007 adds no method: it reads
-- the optional agents[].completion_seq (the waiting episode, research R2)
-- and replies through pane.send_input; see
-- specs/007-waiting-agents/contracts/herdr.md. Feature 016 adds no method:
-- refresh() re-subscribes and re-reads with the existing events.subscribe
-- and session.snapshot (specs/016-projects-sync-across-tabs/contracts/refresh.md).
-- Feature 017 adds the read method pane.process_info (the first pane
-- decision of A; specs/017-start-work-on-any-feature/contracts/herdr.md).
local uv = vim.uv

local M = {}

M.MIN_VERSION = '0.9.5'
M.ALLOWED = {
  ping = true, ['session.snapshot'] = true, ['events.subscribe'] = true, ['pane.focus'] = true,
  ['pane.read'] = true, -- Feature 006
  ['pane.process_info'] = true, -- Feature 017: first pane decision
}
-- Feature 005: methods that change Herdr. Only act() sends them.
M.ACTIONS = {
  ['worktree.create'] = true, ['worktree.open'] = true, ['worktree.remove'] = true,
  ['workspace.report_metadata'] = true, ['workspace.focus'] = true,
  ['tab.create'] = true, ['agent.start'] = true,
  ['pane.send_input'] = true, -- Feature 006: the inbox's confirmed answer
}
-- Expected result.type per action method (contract table); nil = any result.
M.ACTION_RESULTS = {
  ['worktree.create'] = 'worktree_created', ['worktree.open'] = 'worktree_opened',
  ['worktree.remove'] = 'worktree_removed', ['agent.start'] = 'agent_started',
  ['workspace.report_metadata'] = 'ok', ['tab.create'] = 'tab_created',
  ['pane.send_input'] = 'ok',
}
M.CONNECT_TIMEOUT_MS = 2000
M.REPLY_TIMEOUT_MS = 3000
-- Actions run git (worktree.*) or wait for a program to launch (agent.start
-- with timeout_ms 10000), so their replies may take longer than a read.
M.ACTION_REPLY_TIMEOUT_MS = { ['agent.start'] = 13000, default = 10000 }
M.READ_DELAY_MS = 100
M.BACKOFF_MS = { 500, 1000, 2000, 5000, 10000 }
M.SESSION_EVENTS = {
  'pane.created', 'pane.closed', 'pane.exited', 'pane.agent_detected', 'pane.moved',
  'workspace.metadata_updated', 'workspace.closed',
}

---------------------------------------------------------------------------
-- Transport
---------------------------------------------------------------------------

--- $HERDR_SOCKET_PATH, else vim.g.specforge.herdr_socket, else the default.
function M.socket_path()
  local env = vim.env.HERDR_SOCKET_PATH
  if type(env) == 'string' and env ~= '' then
    return env
  end
  local cfg = type(vim.g.specforge) == 'table' and vim.g.specforge.herdr_socket or nil
  if type(cfg) == 'string' and cfg ~= '' then
    return vim.fs.normalize(cfg)
  end
  return (uv.os_homedir() or '') .. '/.config/herdr/herdr.sock'
end

local function display(path)
  local home = uv.os_homedir()
  if home and home ~= '' and path:sub(1, #home + 1) == home .. '/' then
    return '~' .. path:sub(#home + 1)
  end
  return path
end

local function connect_error(err, path)
  if tostring(err):match('ENOENT') then
    return 'Herdr is not running (no socket at ' .. display(path) .. ')'
  end
  return 'Herdr is not reachable'
end

local function decode(line)
  local ok, obj = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
  if ok and type(obj) == 'table' then
    return obj
  end
  return nil
end

local inflight = {} -- cancel functions of requests still waiting for a reply

local next_id = 0
local function new_id()
  next_id = next_id + 1
  return 'specforge-' .. uv.os_getpid() .. '-' .. next_id
end

local function close_handle(h)
  if h and not h:is_closing() then
    h:close()
  end
end

--- Send one request on its own connection. cb(err, result, kind, code) on
--- the main loop; kind is 'transport' (not reachable), 'server' (error
--- reply; code is its error code) or 'invalid'. Not exported: request()
--- and act() check the method first.
local function send(method, params, cb, reply_ms)
  local path = M.socket_path()
  local pipe = uv.new_pipe(false)
  local timer = uv.new_timer()
  local done = false
  local cancel
  local function deliver(err, raw, kind)
    if kind ~= 'raw' then
      return cb(err, nil, kind)
    end
    local obj = decode(raw)
    if not obj then
      return cb('incompatible Herdr interface: reply is not JSON', nil, 'invalid')
    end
    if type(obj.error) == 'table' then
      return cb(tostring(obj.error.code) .. ': ' .. tostring(obj.error.message), nil, 'server', obj.error.code,
        obj.error.message)
    end
    return cb(nil, obj.result)
  end
  local function finish(err, raw, kind)
    if done then
      return
    end
    done = true
    inflight[cancel] = nil
    timer:stop()
    close_handle(timer)
    close_handle(pipe)
    vim.schedule(function()
      deliver(err, raw, kind)
    end)
  end
  --- Close the connection without calling back (M.stop).
  cancel = function()
    if not done then
      done = true
      inflight[cancel] = nil
      timer:stop()
      close_handle(timer)
      close_handle(pipe)
    end
  end
  inflight[cancel] = true
  timer:start(M.CONNECT_TIMEOUT_MS, 0, function()
    finish('Herdr is not reachable', nil, 'transport')
  end)
  local line = vim.json.encode({ id = new_id(), method = method, params = params or vim.empty_dict() }) .. '\n'
  pipe:connect(path, function(cerr)
    if done then
      return
    end
    if cerr then
      finish(connect_error(cerr, path), nil, 'transport')
      return
    end
    timer:stop()
    timer:start(reply_ms or M.REPLY_TIMEOUT_MS, 0, function()
      finish('Herdr is not reachable', nil, 'transport')
    end)
    pipe:write(line)
    local buf = ''
    pipe:read_start(function(rerr, chunk)
      if rerr then
        finish('Herdr is not reachable', nil, 'transport')
      elseif not chunk then
        finish('Herdr closed the connection without a reply', nil, 'transport')
      else
        buf = buf .. chunk
        local first = buf:match('^(.-)\n')
        if first then
          finish(nil, first, 'raw')
        end
      end
    end)
  end)
end

--- Send one read method (ALLOWED). cb(err, result, kind) on the main loop.
function M.request(method, params, cb)
  if not M.ALLOWED[method] then
    error('specforge.herdr: method not allowed: ' .. tostring(method), 2)
  end
  send(method, params, function(err, res, kind)
    cb(err, res, kind)
  end)
end

---------------------------------------------------------------------------
-- Actions (Feature 005)
---------------------------------------------------------------------------

local live_action = nil -- the action now running, if any

-- An action reports back within its timeouts; one older than this is
-- taken as lost, so actions never stay blocked.
M.ACTION_MAX_MS = 120000

--- The name of the action now running, or nil.
function M.action_running()
  if live_action and vim.uv.now() - live_action.started < M.ACTION_MAX_MS then
    return live_action.name
  end
  return nil
end

--- Start an action the developer confirmed. Returns its token, or nil and
--- the running action's name while another action runs: one action at a
--- time, so a 005 feature action and an inbox answer never take each
--- other's token (006 Review 1 B1).
function M.begin_action(name)
  local running = M.action_running()
  if running then
    return nil, running
  end
  live_action = { name = tostring(name), started = vim.uv.now() }
  return live_action
end

function M.end_action(token)
  if token and live_action == token then
    live_action = nil
  end
end

--- One line, no control characters, at most 200 characters.
local function one_line(s)
  s = tostring(s or ''):gsub('\27%[[0-?]*[ -/]*[@-~]', ''):gsub('\27.?', '')
  s = s:match('^[^\n\r]*') or ''
  s = s:gsub('[%z\1-\31\127]', ''):gsub('%s+', ' ')
  s = vim.trim(s)
  if #s > 200 then
    s = s:sub(1, 199) .. '…'
  end
  return s
end
M._one_line = one_line

--- Send an action method. `token` must be the live action's token, or this
--- raises. cb(err, result) on the main loop; err = {code, message} with
--- message sanitized to one line. code is Herdr's error code, 'transport'
--- when the outcome is unknown (timeout, connection lost) or 'invalid'.
function M.act(method, params, token, cb)
  if not M.ACTIONS[method] then
    error('specforge.herdr: not an action method: ' .. tostring(method), 2)
  end
  if token == nil or token ~= live_action then
    error('specforge.herdr: action method without the live action token: ' .. tostring(method), 2)
  end
  local reply_ms = M.ACTION_REPLY_TIMEOUT_MS[method] or M.ACTION_REPLY_TIMEOUT_MS.default
  send(method, params, function(err, res, kind, code, msg)
    if err then
      if kind == 'server' then
        return cb({ code = one_line(code), message = one_line(msg) })
      end
      return cb({ code = kind == 'invalid' and 'invalid' or 'transport', message = one_line(err) })
    end
    local want = M.ACTION_RESULTS[method]
    if want and (type(res) ~= 'table' or res.type ~= want) then
      return cb({ code = 'invalid', message = 'incompatible Herdr interface: ' .. method .. ' did not return ' .. want })
    end
    cb(nil, res)
  end, reply_ms)
end

--- Open an event stream. on_start() after subscription_started, on_line(obj)
--- for each later {event, data} line, on_end(reason, kind) once on EOF, an
--- error line, a socket error or an invalid line. All on the main loop.
--- Returns a handle with close(); after close no callback runs.
function M.subscribe(subs, on_line, on_end, on_start)
  local path = M.socket_path()
  local pipe = uv.new_pipe(false)
  local timer = uv.new_timer()
  local h = { closed = false }
  local started, ended = false, false
  local function stop_timer()
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
  end
  function h.close()
    h.closed = true
    stop_timer()
    close_handle(pipe)
  end
  local function finish(reason, kind)
    if ended then
      return
    end
    ended = true
    stop_timer()
    close_handle(pipe)
    vim.schedule(function()
      if not h.closed then
        h.closed = true
        on_end(reason, kind)
      end
    end)
  end
  local function handle_line(line)
    vim.schedule(function()
      if h.closed then
        return
      end
      local obj = decode(line)
      if not obj then
        return finish('incompatible Herdr interface: event line is not JSON', 'invalid')
      end
      if type(obj.error) == 'table' then
        if obj.error.code == 'events_lost' then
          return finish('events lost', 'lost')
        end
        return finish(tostring(obj.error.code) .. ': ' .. tostring(obj.error.message), 'server')
      end
      if not started then
        if type(obj.result) == 'table' and obj.result.type == 'subscription_started' then
          started = true
          if on_start then
            on_start()
          end
        else
          finish('incompatible Herdr interface: subscription not started', 'invalid')
        end
        return
      end
      if type(obj.event) ~= 'string' then
        return finish('incompatible Herdr interface: event line has no event', 'invalid')
      end
      on_line(obj)
    end)
  end
  timer:start(M.CONNECT_TIMEOUT_MS, 0, function()
    finish('Herdr is not reachable', 'transport')
  end)
  local req = vim.json.encode({ id = new_id(), method = 'events.subscribe', params = { subscriptions = subs } }) .. '\n'
  pipe:connect(path, function(cerr)
    if ended or h.closed then
      return
    end
    if cerr then
      return finish(connect_error(cerr, path), 'transport')
    end
    timer:stop()
    timer:start(M.REPLY_TIMEOUT_MS, 0, function()
      if not started then
        finish('Herdr is not reachable', 'transport')
      end
    end)
    pipe:write(req)
    local buf = ''
    pipe:read_start(function(rerr, chunk)
      if rerr then
        return finish('event stream failed', 'transport')
      end
      if not chunk then
        -- Deliver lines already received before reporting the end.
        vim.schedule(function()
          finish('Herdr closed the event stream', 'eof')
        end)
        return
      end
      buf = buf .. chunk
      while true do
        local line, rest = buf:match('^(.-)\n(.*)$')
        if not line then
          break
        end
        buf = rest
        if line ~= '' then
          handle_line(line)
        end
      end
    end)
  end)
  return h
end

---------------------------------------------------------------------------
-- Validation (data model: Validation of Herdr responses)
---------------------------------------------------------------------------

local function parse_version(v)
  local a, b, c = tostring(v):match('^v?(%d+)%.(%d+)%.(%d+)')
  if not a then
    return nil
  end
  return { tonumber(a), tonumber(b), tonumber(c) }
end

function M.version_ok(v)
  local have, need = parse_version(v), parse_version(M.MIN_VERSION)
  if not have then
    return false
  end
  for i = 1, 3 do
    if have[i] ~= need[i] then
      return have[i] > need[i]
    end
  end
  return true
end

local function is_int(x)
  return type(x) == 'number' and x == math.floor(x)
end

--- Returns nil when ok, else a reason.
function M.validate_ping(r)
  if type(r) ~= 'table' or r.type ~= 'pong' then
    return 'incompatible Herdr interface: ping.type is not "pong"'
  end
  if type(r.version) ~= 'string' then
    return 'incompatible Herdr interface: ping.version missing'
  end
  if not is_int(r.protocol) then
    return 'incompatible Herdr interface: ping.protocol missing'
  end
  if not M.version_ok(r.version) then
    return 'Herdr ' .. r.version .. ' found; SpecForge needs ' .. M.MIN_VERSION .. ' or later'
  end
  return nil
end

local function is_array(x)
  return type(x) == 'table' and (next(x) == nil or vim.islist(x))
end

--- Returns nil when ok, else the path of the first failing field.
function M.validate_snapshot(r)
  if type(r) ~= 'table' or type(r.snapshot) ~= 'table' then
    return 'snapshot'
  end
  local s = r.snapshot
  if s.version == nil then
    return 'snapshot.version'
  end
  for _, k in ipairs({ 'panes', 'workspaces', 'agents' }) do
    if not is_array(s[k]) then
      return 'snapshot.' .. k
    end
  end
  local opt_str = { 'cwd', 'foreground_cwd', 'agent', 'display_agent' }
  for i, p in ipairs(s.panes) do
    local at = 'snapshot.panes[' .. i .. ']'
    if type(p) ~= 'table' then
      return at
    end
    for _, k in ipairs({ 'pane_id', 'workspace_id', 'agent_status' }) do
      if type(p[k]) ~= 'string' then
        return at .. '.' .. k
      end
    end
    for _, k in ipairs(opt_str) do
      if p[k] ~= nil and type(p[k]) ~= 'string' then
        return at .. '.' .. k
      end
    end
    for _, k in ipairs({ 'tokens', 'state_labels' }) do
      if p[k] ~= nil and type(p[k]) ~= 'table' then
        return at .. '.' .. k
      end
    end
    -- Feature 006: the episode identity (contracts/herdr.md).
    if p.terminal_id ~= nil and type(p.terminal_id) ~= 'string' then
      return at .. '.terminal_id'
    end
    if p.agent_session ~= nil and (type(p.agent_session) ~= 'table' or type(p.agent_session.value) ~= 'string') then
      return at .. '.agent_session'
    end
  end
  for i, w in ipairs(s.workspaces) do
    local at = 'snapshot.workspaces[' .. i .. ']'
    if type(w) ~= 'table' or type(w.workspace_id) ~= 'string' then
      return at .. '.workspace_id'
    end
    if w.tokens ~= nil and type(w.tokens) ~= 'table' then
      return at .. '.tokens'
    end
    -- Feature 008 (R7): the name Herdr's sidebar shows, optional.
    if w.label ~= nil and type(w.label) ~= 'string' then
      return at .. '.label'
    end
  end
  for i, a in ipairs(s.agents) do
    if type(a) ~= 'table' or type(a.pane_id) ~= 'string' then
      return 'snapshot.agents[' .. i .. '].pane_id'
    end
    if a.state_change_seq ~= nil and not is_int(a.state_change_seq) then
      return 'snapshot.agents[' .. i .. '].state_change_seq'
    end
    -- Feature 007: an integer, null or absent.
    if a.completion_seq ~= nil and a.completion_seq ~= vim.NIL and not is_int(a.completion_seq) then
      return 'snapshot.agents[' .. i .. '].completion_seq'
    end
  end
  return nil
end

---------------------------------------------------------------------------
-- Connection state machine (data model diagram)
---------------------------------------------------------------------------

local C = nil -- current connection, nil when stopped
local generation = 0

local function alive(c)
  return C == c and c ~= nil
end

local function notify(c, fresh)
  if not alive(c) then
    return
  end
  c.on_change({
    status = c.status, reason = c.reason, version = c.version, protocol = c.protocol,
    snapshot = c.snapshot, confirmed_at = c.confirmed_at, fresh = fresh or false,
  })
end

local function close_subs(c)
  if c.sub then
    c.sub.close()
    c.sub = nil
  end
  if c.pending then
    c.pending.close()
    c.pending = nil
  end
end

local function stop_timer(c, key)
  local t = c[key]
  c[key] = nil
  if t and not t:is_closing() then
    t:stop()
    t:close()
  end
end

local connect -- forward

local function schedule_retry(c)
  c.retry = math.min(c.retry + 1, #M.BACKOFF_MS)
  stop_timer(c, 'retry_timer')
  c.retry_timer = uv.new_timer()
  c.retry_timer:start(M.BACKOFF_MS[c.retry], 0, function()
    vim.schedule(function()
      if alive(c) then
        stop_timer(c, 'retry_timer')
        connect(c)
      end
    end)
  end)
end

--- Events may have been missed, or Herdr went away: mark uncertain (or
--- unavailable when nothing was confirmed yet) and reconnect with back-off.
local function lost(c, reason)
  if not alive(c) then
    return
  end
  c.epoch = c.epoch + 1
  close_subs(c)
  stop_timer(c, 'read_timer')
  c.reading, c.again, c.again_check = false, false, nil
  if c.snapshot then
    c.status, c.reason = 'uncertain', reason .. '; re-reading'
  else
    c.status, c.reason = 'unavailable', reason
  end
  notify(c)
  schedule_retry(c)
end

local function incompatible(c, reason)
  if not alive(c) then
    return
  end
  c.epoch = c.epoch + 1
  close_subs(c)
  stop_timer(c, 'read_timer')
  stop_timer(c, 'retry_timer')
  c.status, c.reason, c.snapshot = 'incompatible', reason, nil
  notify(c)
end

local function subscriptions(ids)
  local subs = {}
  for _, t in ipairs(M.SESSION_EVENTS) do
    subs[#subs + 1] = { type = t }
  end
  for _, id in ipairs(ids) do
    subs[#subs + 1] = { type = 'pane.agent_status_changed', pane_id = id }
  end
  return subs
end

local function pane_ids(snapshot)
  local ids = {}
  for _, p in ipairs(snapshot.panes) do
    ids[#ids + 1] = p.pane_id
  end
  table.sort(ids)
  return ids
end

local read, schedule_read -- forward

--- Open a stream for `ids`; once it has started it replaces the current one
--- (new first, then the old one is closed), then after() runs.
local function open_sub(c, ids, after)
  local epoch = c.epoch
  if c.pending then
    c.pending.close()
  end
  local h
  h = M.subscribe(subscriptions(ids), function()
    if alive(c) and c.sub == h then
      c.last_event = uv.now() -- Feature 016: the missed-event check
      schedule_read(c)
    end
  end, function(reason, kind)
    if not alive(c) or c.epoch ~= epoch or (c.sub ~= h and c.pending ~= h) then
      return
    end
    if kind == 'invalid' then
      incompatible(c, reason)
    else
      lost(c, reason)
    end
  end, function()
    if not alive(c) or c.epoch ~= epoch or c.pending ~= h then
      return
    end
    local old = c.sub
    c.sub, c.pending, c.ids = h, nil, ids
    if old then
      old.close()
    end
    after()
  end)
  c.pending = h
end

--- Feature 016: agent states by pane, to compare a refresh's read with the
--- snapshot held when it was asked for.
local function agent_states(s)
  local out = {}
  for _, a in ipairs(s and s.agents or {}) do
    local seq = a.completion_seq
    out[a.pane_id] = tostring(a.agent_status) .. '/' .. (seq ~= nil and seq ~= vim.NIL and tostring(seq) or '')
  end
  return out
end

--- `check` is passed only by refresh() (Feature 016): { snapshot,
--- last_event, epoch } when it was asked for. A read it starts that finds
--- other agent states with no stream line in between means events were
--- missed.
read = function(c, check)
  if not alive(c) then
    return
  end
  if c.reading then
    c.again = true
    c.again_check = check or c.again_check
    return
  end
  c.reading, c.again = true, false
  local epoch = c.epoch
  M.request('session.snapshot', {}, function(err, res, kind)
    if not alive(c) or c.epoch ~= epoch then
      return
    end
    c.reading = false
    if err then
      if kind == 'invalid' then
        return incompatible(c, err)
      end
      return lost(c, err)
    end
    local bad = M.validate_snapshot(res)
    if bad then
      return incompatible(c, 'incompatible Herdr interface: ' .. bad .. ' missing or invalid')
    end
    if check and check.epoch == c.epoch and c.last_event == check.last_event
      and not vim.deep_equal(agent_states(check.snapshot), agent_states(res.snapshot)) then
      vim.notify('Herdr events were missed; re-subscribed', vim.log.levels.WARN, { title = 'SpecForge' })
    end
    c.snapshot = res.snapshot
    c.status, c.reason, c.retry = 'live', nil, 0
    c.confirmed_at = os.time()
    notify(c, true)
    local ids = pane_ids(res.snapshot)
    local next_check
    if c.again then
      next_check, c.again_check = c.again_check, nil
    end
    if not vim.deep_equal(ids, c.ids) then
      open_sub(c, ids, function()
        read(c, next_check)
      end)
    elseif c.again then
      read(c, next_check)
    end
  end)
end

schedule_read = function(c)
  if not alive(c) or c.read_timer then
    return
  end
  c.read_timer = uv.new_timer()
  c.read_timer:start(M.READ_DELAY_MS, 0, function()
    vim.schedule(function()
      if alive(c) then
        stop_timer(c, 'read_timer')
        read(c)
      end
    end)
  end)
end

connect = function(c)
  c.epoch = c.epoch + 1
  local epoch = c.epoch
  if not c.snapshot and c.status ~= 'connecting' and c.status ~= 'unavailable' then
    c.status, c.reason = 'connecting', nil
    notify(c)
  end
  M.request('ping', {}, function(err, res, kind)
    if not alive(c) or c.epoch ~= epoch then
      return
    end
    if err then
      if kind == 'invalid' then
        return incompatible(c, err)
      end
      if c.snapshot then
        return lost(c, err)
      end
      c.status, c.reason = 'unavailable', err
      notify(c)
      return schedule_retry(c)
    end
    local bad = M.validate_ping(res)
    if bad then
      return incompatible(c, bad)
    end
    c.version, c.protocol = res.version, res.protocol
    c.ids = nil -- force a fresh subscription
    open_sub(c, c.snapshot and pane_ids(c.snapshot) or {}, function()
      read(c)
    end)
  end)
end

--- Start observing. on_change(state) runs after every change of status and
--- every successful snapshot read. Replaces any earlier connection.
function M.start(on_change)
  M.stop()
  generation = generation + 1
  C = { gen = generation, on_change = on_change, status = 'connecting', retry = 0, epoch = 0 }
  notify(C)
  connect(C)
end

--- Close every connection and timer; no callback runs afterwards.
function M.stop()
  local c = C
  C = nil
  for cancel in pairs(inflight) do
    cancel()
  end
  -- A cancelled request never calls back, so the action it belonged to
  -- never ends: release its token here (006 Review 2 R-L1).
  live_action = nil
  if c then
    c.again_check = nil
    close_subs(c)
    stop_timer(c, 'read_timer')
    stop_timer(c, 'retry_timer')
  end
end

--- Re-read the snapshot as an event would.
function M.resync()
  if C and C.status == 'live' then
    schedule_read(C)
  end
end

--- Feature 016 (research R4): re-subscribe and read one fresh snapshot,
--- only while live. In every other state the back-off timer is already the
--- one connection attempt (FR-010), so this does nothing. A read started
--- here that finds agent states changed with no event in between warns
--- "Herdr events were missed; re-subscribed".
function M.refresh()
  local c = C
  if not c or c.status ~= 'live' then
    return
  end
  -- Review 1 L1: a read already due or running reports a change an event
  -- announced, so the check would call it missed; skip it then.
  local check
  if not (c.read_timer or c.reading) then
    check = { snapshot = c.snapshot, last_event = c.last_event, epoch = c.epoch }
  end
  c.ids = nil
  open_sub(c, pane_ids(c.snapshot), function()
    read(c, check)
  end)
end

--- Read one fresh, validated snapshot now (Feature 005 actions start from
--- it). cb(snapshot | nil, err). Also feeds the observer when it is live.
function M.fresh_snapshot(cb)
  M.request('session.snapshot', {}, function(err, res)
    if err then
      return cb(nil, err)
    end
    local bad = M.validate_snapshot(res)
    if bad then
      return cb(nil, 'incompatible Herdr interface: ' .. bad .. ' missing or invalid')
    end
    if C and C.status == 'live' then
      schedule_read(C)
    end
    cb(res.snapshot)
  end)
end

--- Returns nil when a pane.read result is usable, else a reason (006).
function M.validate_pane_read(r)
  if type(r) ~= 'table' or r.type ~= 'pane_read' or type(r.read) ~= 'table' then
    return 'incompatible Herdr interface: pane.read did not return pane_read'
  end
  if type(r.read.text) ~= 'string' or type(r.read.truncated) ~= 'boolean' then
    return 'incompatible Herdr interface: pane.read text or truncated missing'
  end
  return nil
end

--- Read a pane's screen (source 'visible') or scrollback ('recent', the
--- last `lines` lines) as plain text (Feature 006). cb(err, text).
function M.read_pane(pane_id, source, lines, cb)
  M.request('pane.read', { pane_id = pane_id, source = source, lines = lines, format = 'text', strip_ansi = true },
    function(err, res)
      if err then
        return cb(err)
      end
      local bad = M.validate_pane_read(res)
      if bad then
        return cb(bad)
      end
      cb(nil, res.read.text)
    end)
end

--- Feature 018 (D1): a pane's visible screen with its colours (format
--- 'ansi'), for an adapter that tells dimmed suggestion text in the input
--- box from typed text. cb(err, text).
function M.read_pane_ansi(pane_id, cb)
  M.request('pane.read', { pane_id = pane_id, source = 'visible', format = 'ansi', strip_ansi = false },
    function(err, res)
      if err then
        return cb(err)
      end
      local bad = M.validate_pane_read(res)
      if bad then
        return cb(bad)
      end
      cb(nil, res.read.text)
    end)
end

--- Feature 017: a pane's shell and foreground process group (read-only).
--- cb(err, res).
function M.process_info(pane_id, cb)
  M.request('pane.process_info', { pane_id = pane_id }, cb)
end

--- Ask Herdr to focus a pane (the only request that changes anything).
function M.focus(pane_id, cb)
  M.request('pane.focus', { pane_id = pane_id }, cb)
end

function M.status()
  return C and C.status or nil
end

--- The current subscription handle (tests only: Q-live-016 checks that
--- refresh() replaced it).
function M._sub()
  return C and C.sub or nil
end

return M
