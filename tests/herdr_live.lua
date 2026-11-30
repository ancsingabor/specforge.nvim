-- Q-live boundary check, run by tests/herdr_live.sh against an isolated
-- headless Herdr server (HOME and HERDR_SOCKET_PATH point at a temporary
-- folder). Re-verifies the contract: ping, snapshot shape, cwd, tokens,
-- agent events, events_lost and pane.focus. Exits nonzero on failure.
local uv = vim.uv
local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
vim.opt.runtimepath:prepend(ROOT)
local herdr = require('specforge.herdr')

local LIVE_TMP = assert(os.getenv('LIVE_TMP'), 'run through tests/herdr_live.sh')
local SOCK = herdr.socket_path()
assert(SOCK:sub(1, #LIVE_TMP) == LIVE_TMP, 'refusing to run: socket is not the isolated one: ' .. SOCK)

local function die(msg)
  io.stderr:write('herdr_live: FAIL: ' .. msg .. '\n')
  os.exit(1)
end

local function wait(pred, ms, what)
  if not vim.wait(ms or 5000, pred, 10) then
    die('timed out: ' .. what)
  end
end

--- herdr.request, synchronously.
local function call(method, params)
  local done, e, r
  herdr.request(method, params, function(err, res)
    done, e, r = true, err, res
  end)
  wait(function()
    return done
  end, 8000, method)
  return e, r
end

--- A request outside SpecForge's allow-list, sent by the test itself over a
--- raw pipe (pane.report_agent, workspace.report_metadata).
local raw_n = 0
local function raw(method, params, cb)
  raw_n = raw_n + 1
  local pipe = uv.new_pipe(false)
  pipe:connect(SOCK, function(cerr)
    if cerr then
      pipe:close()
      return vim.schedule(function()
        cb(cerr)
      end)
    end
    pipe:write(vim.json.encode({ id = 'live-' .. raw_n, method = method, params = params }) .. '\n')
    local buf = ''
    pipe:read_start(function(_, chunk)
      buf = buf .. (chunk or '\n')
      if buf:find('\n') then
        pipe:close()
        vim.schedule(function()
          cb(nil, buf:match('^(.-)\n'))
        end)
      end
    end)
  end)
end

local function sh(args)
  local r = vim.system(args, { text = true }):wait()
  if r.code ~= 0 then
    die(table.concat(args, ' ') .. ': ' .. (r.stderr or '') .. (r.stdout or ''))
  end
  return r.stdout
end

local function snapshot()
  local err, res = call('session.snapshot', {})
  if err then
    die('session.snapshot: ' .. err)
  end
  local bad = herdr.validate_snapshot(res)
  if bad then
    die('snapshot fails validation at ' .. bad)
  end
  return res.snapshot
end

-- 1. ping
local err, pong = call('ping', {})
if err then
  die('ping: ' .. err)
end
local bad = herdr.validate_ping(pong)
if bad then
  die(bad)
end
local version = pong.version

-- 2./3. a workspace in a temporary git repository shows its cwd; a token set
-- with the documented CLI command appears in the snapshot
local repo = LIVE_TMP .. '/repo'
vim.fn.mkdir(repo, 'p')
repo = uv.fs_realpath(repo)
sh({ 'git', '-C', repo, 'init', '-q' })
sh({ 'herdr', 'workspace', 'create', '--cwd', repo, '--no-focus' })
local pane_id, ws_id
wait(function()
  for _, p in ipairs(snapshot().panes) do
    local cwd = p.foreground_cwd or p.cwd
    if cwd and (uv.fs_realpath(cwd) or cwd) == repo then
      pane_id, ws_id = p.pane_id, p.workspace_id
      return true
    end
  end
end, 5000, 'a pane whose cwd is the temporary repository')
sh({ 'herdr', 'pane', 'report-metadata', pane_id, '--source', 'manual', '--token', 'specforge_feature=004' })
wait(function()
  for _, p in ipairs(snapshot().panes) do
    if p.pane_id == pane_id and type(p.tokens) == 'table' and p.tokens.specforge_feature == '004' then
      return true
    end
  end
end, 3000, 'token specforge_feature=004 in the snapshot')

-- 4. agent events after pane.report_agent
local seen = {}
local subs = {}
for _, t in ipairs(herdr.SESSION_EVENTS) do
  subs[#subs + 1] = { type = t }
end
subs[#subs + 1] = { type = 'pane.agent_status_changed', pane_id = pane_id }
local ended
local h = herdr.subscribe(subs, function(obj)
  seen[(obj.event:gsub('_', '.'))] = true
end, function(reason)
  ended = reason
end, function()
  raw('pane.report_agent', { pane_id = pane_id, source = 'specforge-live', agent = 'claude', state = 'working' },
    function(rerr, line)
      if rerr or (line and line:find('"error"')) then
        die('pane.report_agent: ' .. tostring(rerr or line))
      end
    end)
end)
wait(function()
  return (seen['pane.agent.detected'] and seen['pane.agent.status.changed']) or ended
end, 8000, 'pane.agent_detected and pane.agent_status_changed')
if ended then
  die('event stream ended early: ' .. ended)
end
h.close()

-- 5. a subscriber that does not read receives events_lost
local lazy = uv.new_pipe(false)
local connected
lazy:connect(SOCK, function(cerr)
  connected = cerr or true
end)
wait(function()
  return connected
end, 3000, 'lazy subscriber connect')
lazy:write(vim.json.encode({ id = 'lazy', method = 'events.subscribe',
  params = { subscriptions = { { type = 'workspace.metadata_updated' } } } }) .. '\n')
local sent, inflight, N = 0, 0, 3000
local function pump()
  while inflight < 32 and sent < N do
    sent, inflight = sent + 1, inflight + 1
    raw('workspace.report_metadata', { workspace_id = ws_id, source = 'specforge-live',
      tokens = { specforge_live = tostring(sent) } }, function()
      inflight = inflight - 1
      pump()
    end)
  end
end
pump()
wait(function()
  return sent == N and inflight == 0
end, 120000, '3,000 workspace.report_metadata calls')
local data = ''
lazy:read_start(function(_, chunk)
  data = data .. (chunk or '')
end)
wait(function()
  return data:find('"events_lost"', 1, true)
end, 10000, 'events_lost on the stream that did not read')
lazy:close()

-- 6. pane.focus on an existing and an unknown pane
local done, ferr
herdr.focus(pane_id, function(e)
  done, ferr = true, e
end)
wait(function()
  return done
end, 5000, 'pane.focus')
if ferr then
  die('pane.focus on ' .. pane_id .. ': ' .. ferr)
end
done, ferr = nil, nil
herdr.focus('w99:p99', function(e)
  done, ferr = true, e
end)
wait(function()
  return done
end, 5000, 'pane.focus unknown')
if not ferr then
  die('pane.focus on an unknown pane did not fail')
end

io.stdout:write('herdr_live: ok (' .. version .. ')\n')
os.exit(0)
