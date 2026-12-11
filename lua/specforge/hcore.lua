-- Herdr-app agents, read from herdr-core (Feature 012, research R5).
-- Read-only: runs only `hc ls --json` and `hc get <t> --json`, and only when
-- the core's socket already answers, because any `hc` call starts a stopped
-- core. Turns each terminal that reports an agent status into a pane-shaped
-- record, so Feature 004's placement and 010's roll-up apply unchanged.
-- Output is untrusted: every string is sanitized; nothing is logged.
local uv = vim.uv
local agents = require('specforge.agents')

local M = {}

M.TIMEOUT_MS = 5000
M.PROBE_MS = 500
local STATES = { working = true, blocked = true, idle = true, done = true }

local function cfg()
  return type(vim.g.specforge) == 'table' and vim.g.specforge or {}
end

local function set(s)
  return type(s) == 'string' and s ~= ''
end

--- The command that runs `hc` (`vim.g.specforge.hc_cmd`, for tests).
function M.cmd()
  local c = cfg().hc_cmd
  return set(c) and c or 'hc'
end

--- herdr-core's socket for this session (its paths.rs rule):
--- vim.g.specforge.hc_socket; $HC_SOCKET; $XDG_RUNTIME_DIR/herdr-core/<s>.sock;
--- <$XDG_STATE_HOME or ~/.local/state>/herdr-core/<s>/<s>.sock, where <s> is
--- $HC_SESSION or "default".
function M.socket_path()
  if set(cfg().hc_socket) then
    return cfg().hc_socket
  end
  if set(vim.env.HC_SOCKET) then
    return vim.env.HC_SOCKET
  end
  local s = set(vim.env.HC_SESSION) and vim.env.HC_SESSION or 'default'
  if set(vim.env.XDG_RUNTIME_DIR) then
    return vim.env.XDG_RUNTIME_DIR .. '/herdr-core/' .. s .. '.sock'
  end
  local state = set(vim.env.XDG_STATE_HOME) and vim.env.XDG_STATE_HOME or (vim.env.HOME .. '/.local/state')
  return state .. '/herdr-core/' .. s .. '/' .. s .. '.sock'
end

--- Does a core answer on the socket? Connects, closes at once, starts
--- nothing. cb(true|false), on the main loop.
function M.probe(cb)
  local path = M.socket_path()
  if not uv.fs_stat(path) then
    return vim.schedule(function()
      cb(false)
    end)
  end
  local pipe = uv.new_pipe(false)
  local timer = uv.new_timer()
  local finished = false
  local function finish(ok)
    if finished then
      return
    end
    finished = true
    timer:stop()
    timer:close()
    if not pipe:is_closing() then
      pipe:close()
    end
    vim.schedule(function()
      cb(ok)
    end)
  end
  timer:start(M.PROBE_MS, 0, function()
    finish(false)
  end)
  pipe:connect(path, function(err)
    finish(err == nil)
  end)
end

local function decode(text)
  local ok, v = pcall(vim.json.decode, text or '', { luanil = { object = true, array = true } })
  return ok and v or nil
end

--- Pure: pane-shaped records from `hc ls --json` and the `hc get` replies
--- (address -> decoded object, or nil when it failed). Returns panes and the
--- matching agents[] entries.
function M.records(ls, gets)
  local panes, list = {}, {}
  local terms = type(ls) == 'table' and ls.terminals or nil
  if type(terms) ~= 'table' then
    return panes, list
  end
  gets = gets or {}
  for _, t in ipairs(terms) do
    local address = type(t) == 'table' and agents.sanitize(t.address) or ''
    local status = type(t) == 'table' and t.status or nil
    if type(status) == 'table' then
      status = status.state
    end
    if address ~= '' and set(status) then
      local got = gets[t.address]
      local labels = {}
      if type(got) == 'table' and type(got.labels) == 'table' then
        for k, v in pairs(got.labels) do
          if type(k) == 'string' and type(v) == 'string' then
            labels[agents.sanitize(k, 200)] = agents.sanitize(v, 200)
          end
        end
      end
      -- `cwd` is where the terminal's shell started; the agent runs where
      -- its foreground program is (dogfooding 2026-12-11: a shell opened in
      -- ~, then `cd repo && claude`). Feature 004 prefers foreground_cwd.
      local fg = type(got) == 'table' and type(got.foreground) == 'table' and got.foreground.cwd or nil
      local id = 'app:' .. address
      panes[#panes + 1] = {
        pane_id = id,
        agent = agents.sanitize(t.agent),
        agent_status = STATES[status] and status or 'unknown',
        cwd = type(t.cwd) == 'string' and t.cwd or nil,
        foreground_cwd = type(fg) == 'string' and fg or nil,
        tokens = labels,
        origin = 'app',
      }
      list[#list + 1] = { pane_id = id }
    end
  end
  return panes, list
end

local function run(args, cb)
  local cmd = vim.list_extend({ M.cmd() }, args)
  -- Review 1 L1: hc talks to the socket the probe found, never resolves its
  -- own (which could start a core).
  local opts = { text = true, timeout = M.TIMEOUT_MS, stdin = false, env = { HC_SOCKET = M.socket_path() } }
  local ok, err = pcall(vim.system, cmd, opts, function(r)
    vim.schedule(function()
      if r.code == 0 and r.signal == 0 then
        cb(decode(r.stdout))
      else
        cb(nil)
      end
    end)
  end)
  if not ok then
    vim.schedule(function()
      cb(nil, err)
    end)
  end
end

--- Read the app's agents. cb(panes, agents), or cb(nil) on any failure
--- (no hc, no core, timeout, bad output). Runs no hc when the probe fails.
--- alive(), optional: checked before each further hc call; when it returns
--- false the read stops and cb(nil) runs (Review 1 L2).
function M.read(cb, alive)
  alive = alive or function()
    return true
  end
  if vim.fn.executable(M.cmd()) ~= 1 then
    return vim.schedule(function()
      cb(nil)
    end)
  end
  M.probe(function(up)
    if not up or not alive() then
      return cb(nil)
    end
    run({ 'ls', '--json' }, function(ls)
      if type(ls) ~= 'table' or type(ls.terminals) ~= 'table' or not alive() then
        return cb(nil)
      end
      local want = {}
      for _, t in ipairs(ls.terminals) do
        -- Only plain addresses (t7, machine/t7) reach the command line.
        if type(t) == 'table' and type(t.address) == 'string' and t.address:match('^%w[%w/_.-]*$')
          and t.status ~= nil then
          want[#want + 1] = t.address
        end
      end
      local gets, pending = {}, #want + 1
      local function step()
        pending = pending - 1
        if pending == 0 then
          cb(M.records(ls, gets))
        end
      end
      for _, address in ipairs(want) do
        run({ 'get', address, '--json' }, function(got)
          gets[address] = got
          step()
        end)
      end
      step()
    end)
  end)
end

return M
