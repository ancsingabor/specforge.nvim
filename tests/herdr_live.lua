-- Q-live boundary check, run by tests/herdr_live.sh against an isolated
-- headless Herdr server (HOME and HERDR_SOCKET_PATH point at a temporary
-- folder). Re-verifies the contract: ping, snapshot shape, cwd, tokens,
-- agent events, events_lost and pane.focus (004), the action methods of
-- Feature 005 (Q-live-005), and pane.read and pane.send_input with a
-- line-reading fake agent (Q-live-006), and a finished turn that asks
-- something, read and replied to (Q-live-007), and text sent with no keys
-- that waits unsubmitted (Q-live-008), and a Herdr-app agent read from an
-- isolated herdr-core (Q-live-012, Feature 012). Exits nonzero on failure.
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

-- Q-live-005 (Feature 005): the action methods, through herdr.act, on a
-- scratch repository under LIVE_TMP.
local function act(method, params)
  local token = herdr.begin_action('q-live-005')
  local done, e, r
  herdr.act(method, params, token, function(err, res)
    done, e, r = true, err, res
  end)
  wait(function()
    return done
  end, 20000, method)
  herdr.end_action(token)
  return e, r
end

local function find_ws(pred)
  for _, w in ipairs(snapshot().workspaces) do
    if pred(w) then
      return w
    end
  end
end

local repo5 = LIVE_TMP .. '/repo5'
vim.fn.mkdir(repo5, 'p')
repo5 = uv.fs_realpath(repo5)
sh({ 'git', '-C', repo5, 'init', '-q', '-b', 'main' })
sh({ 'git', '-C', repo5, '-c', 'user.email=t@example.invalid', '-c', 'user.name=t', '-c', 'commit.gpgsign=false',
  'commit', '-q', '--allow-empty', '-m', 'init' })
local wt = LIVE_TMP .. '/repo5.worktrees/007-live'

-- 1. worktree.create with an explicit path
local cerr, created = act('worktree.create', { cwd = repo5, branch = '007-live', base = 'main', path = wt,
  label = '007-live', focus = false })
if cerr then
  die('worktree.create: ' .. cerr.code .. ': ' .. cerr.message)
end
wt = uv.fs_realpath(wt) or die('worktree folder missing after worktree.create')
local ws_id = created.workspace and created.workspace.workspace_id
if type(ws_id) ~= 'string' or type(created.root_pane) ~= 'table' or type(created.root_pane.pane_id) ~= 'string' then
  die('worktree_created without workspace.workspace_id or root_pane.pane_id')
end
if sh({ 'git', '-C', repo5, 'rev-parse', '--verify', '-q', 'refs/heads/007-live' }) == '' then
  die('branch 007-live not created')
end
wait(function()
  return find_ws(function(w)
    return w.workspace_id == ws_id and type(w.worktree) == 'table'
      and (uv.fs_realpath(w.worktree.checkout_path) or w.worktree.checkout_path) == wt
  end)
end, 3000, 'worktree.checkout_path in the snapshot')

-- 2. workspace.report_metadata
local merr = act('workspace.report_metadata', { workspace_id = ws_id, source = 'specforge',
  tokens = { specforge_feature = '007-live' } })
if merr then
  die('workspace.report_metadata: ' .. merr.code)
end
wait(function()
  return find_ws(function(w)
    return w.workspace_id == ws_id and type(w.tokens) == 'table' and w.tokens.specforge_feature == '007-live'
  end)
end, 3000, 'specforge_feature on the workspace')

-- 2b. A null token clears the label (X on a main-checkout feature), and
-- setting it again works. Review 1 B2: X never closes such a workspace.
merr = act('workspace.report_metadata', { workspace_id = ws_id, source = 'specforge',
  tokens = { specforge_feature = vim.NIL } })
if merr then
  die('workspace.report_metadata (clear): ' .. merr.code)
end
wait(function()
  return find_ws(function(w)
    return w.workspace_id == ws_id and (type(w.tokens) ~= 'table' or w.tokens.specforge_feature == nil)
  end)
end, 3000, 'specforge_feature cleared by a null token')
merr = act('workspace.report_metadata', { workspace_id = ws_id, source = 'specforge',
  tokens = { specforge_feature = '007-live' } })
if merr then
  die('workspace.report_metadata (set again): ' .. merr.code)
end

-- 3. worktree.open on the same path returns the same workspace
local oerr, opened = act('worktree.open', { cwd = repo5, path = wt, label = '007-live', focus = false })
if oerr then
  die('worktree.open: ' .. oerr.code)
end
if opened.workspace.workspace_id ~= ws_id then
  die('worktree.open returned another workspace: ' .. tostring(opened.workspace.workspace_id))
end

-- 4. tab.create, then agent.start with an unsupported kind
local terr, tab = act('tab.create', { workspace_id = ws_id, cwd = wt, focus = false })
if terr or type(tab.root_pane) ~= 'table' then
  die('tab.create: ' .. tostring(terr and terr.code))
end
local aerr = act('agent.start', { name = 'nope-007', kind = 'specforge-no-such-kind', args = {},
  pane_id = tab.root_pane.pane_id, timeout_ms = 10000 })
if not aerr or aerr.code ~= 'unsupported_agent_kind' then
  die('agent.start with an unsupported kind: expected unsupported_agent_kind, got ' .. tostring(aerr and aerr.code))
end
local ferr = act('workspace.focus', { workspace_id = ws_id })
if ferr then
  die('workspace.focus: ' .. ferr.code)
end

-- 5. worktree.remove: dirty refused, main checkout refused, clean removed
local f = assert(io.open(wt .. '/untracked.txt', 'w'))
f:write('x\n')
f:close()
local derr = act('worktree.remove', { workspace_id = ws_id })
if not derr or derr.code ~= 'dirty_worktree_requires_force' then
  die('dirty worktree: expected dirty_worktree_requires_force, got ' .. tostring(derr and derr.code))
end
os.remove(wt .. '/untracked.txt')
local main_ws = find_ws(function(w)
  return w.workspace_id ~= ws_id and type(w.worktree) == 'table'
    and (uv.fs_realpath(w.worktree.checkout_path) or w.worktree.checkout_path) == repo5
end)
if main_ws then
  local nerr = act('worktree.remove', { workspace_id = main_ws.workspace_id })
  if not nerr or nerr.code ~= 'not_linked_worktree' then
    die('main checkout: expected not_linked_worktree, got ' .. tostring(nerr and nerr.code))
  end
else
  io.stdout:write('herdr_live: note: no repo-parent workspace for the main checkout; main refusal not probed\n')
end
local rerr, removed = act('worktree.remove', { workspace_id = ws_id })
if rerr then
  die('worktree.remove (clean): ' .. rerr.code .. ': ' .. rerr.message)
end
if removed.type ~= 'worktree_removed' or uv.fs_stat(wt) then
  die('worktree not removed')
end
if sh({ 'git', '-C', repo5, 'rev-parse', '--verify', '-q', 'refs/heads/007-live' }) == '' then
  die('branch 007-live was deleted')
end
io.stdout:write('herdr_live: Q-live-005 ok\n')

-- Q-live-006 (Feature 006): read a blocked agent's question and answer it.
local function raw_sync(method, params)
  local done, e, line
  raw(method, params, function(err, l)
    done, e, line = true, err, l
  end)
  wait(function()
    return done
  end, 8000, method)
  if e then
    die(method .. ': ' .. tostring(e))
  end
  return vim.json.decode(line)
end

local function error_code(obj)
  return type(obj.error) == 'table' and obj.error.code or nil
end

local dir6 = LIVE_TMP .. '/q6'
vim.fn.mkdir(dir6, 'p')
dir6 = uv.fs_realpath(dir6)
sh({ 'herdr', 'workspace', 'create', '--cwd', dir6, '--no-focus' })
local p6
wait(function()
  for _, p in ipairs(snapshot().panes) do
    local cwd = p.foreground_cwd or p.cwd
    if cwd and (uv.fs_realpath(cwd) or cwd) == dir6 then
      p6 = p.pane_id
      return true
    end
  end
end, 5000, 'a pane in the Q-live-006 workspace')
local agent_script = ROOT .. '/tests/fixtures/fake_agent.sh'
local serr = act('pane.send_input', { pane_id = p6, text = agent_script, keys = { 'Enter' } })
if serr then
  die('pane.send_input (start the fake agent): ' .. serr.code .. ': ' .. serr.message)
end
local function agent6(s)
  local pane, agent
  for _, p in ipairs(s.panes) do
    if p.pane_id == p6 then
      pane = p
    end
  end
  for _, a in ipairs(s.agents) do
    if a.pane_id == p6 then
      agent = a
    end
  end
  return pane, agent
end
local seq_blocked
wait(function()
  local p, a = agent6(snapshot())
  if p and p.agent_status == 'blocked' and a then
    seq_blocked = a.state_change_seq
    return true
  end
end, 10000, 'the fake agent reports blocked')
local p, _ = agent6(snapshot())
if type(p.terminal_id) ~= 'string' then
  die('snapshot pane has no terminal_id')
end
if type(seq_blocked) ~= 'number' or seq_blocked ~= math.floor(seq_blocked) then
  die('snapshot agent has no integer state_change_seq')
end
local visible
wait(function()
  local done, e, t
  herdr.read_pane(p6, 'visible', nil, function(err, text)
    done, e, t = true, err, text
  end)
  wait(function()
    return done
  end, 5000, 'pane.read')
  if e then
    die('pane.read: ' .. e)
  end
  visible = t
  return t:find('Do you want to proceed?', 1, true) ~= nil
end, 5000, 'the question in pane.read (visible)')
local prompt = raw_sync('agent.prompt', { target = p6, text = 'hello' })
if error_code(prompt) ~= 'agent_blocked' then
  die('agent.prompt on a blocked agent: expected agent_blocked, got ' .. vim.inspect(prompt))
end
local keys = raw_sync('pane.send_keys', { pane_id = p6, keys = { 'NoSuchKey' } })
if error_code(keys) ~= 'invalid_key' then
  die('pane.send_keys with an unknown key: expected invalid_key, got ' .. vim.inspect(keys))
end
local merr6 = act('pane.send_input', { pane_id = 'w99:p99', text = 'y', keys = { 'Enter' } })
if not merr6 or merr6.code ~= 'pane_not_found' then
  die('pane.send_input to a missing pane: expected pane_not_found, got ' .. tostring(merr6 and merr6.code))
end
local aerr6 = act('pane.send_input', { pane_id = p6, text = 'y', keys = { 'Enter' } })
if aerr6 then
  die('pane.send_input (answer): ' .. aerr6.code .. ': ' .. aerr6.message)
end
wait(function()
  local done, t
  herdr.read_pane(p6, 'visible', nil, function(_, text)
    done, t = true, text
  end)
  wait(function()
    return done
  end, 5000, 'pane.read')
  return t and t:find('GOT:[y]', 1, true) ~= nil
end, 5000, 'GOT:[y] on the screen')
-- The agent reports idle; Herdr shows an idle agent whose pane is not
-- focused as done (completion not yet seen).
wait(function()
  local pp, a = agent6(snapshot())
  return pp and (pp.agent_status == 'idle' or pp.agent_status == 'done') and a and a.state_change_seq > seq_blocked
end, 5000, 'the agent idle (or done) with a higher state_change_seq')
io.stdout:write('herdr_live: Q-live-006 ok\n')

-- Q-live-007 (Feature 007): a finished turn that asks something; its
-- completion_seq, its question on screen, agent.prompt refused, and the
-- reply through pane.send_input.
local dir7 = LIVE_TMP .. '/q7'
vim.fn.mkdir(dir7, 'p')
dir7 = uv.fs_realpath(dir7)
sh({ 'herdr', 'workspace', 'create', '--cwd', dir7, '--no-focus' })
local p7
wait(function()
  for _, pp in ipairs(snapshot().panes) do
    local cwd = pp.foreground_cwd or pp.cwd
    if cwd and (uv.fs_realpath(cwd) or cwd) == dir7 then
      p7 = pp.pane_id
      return true
    end
  end
end, 5000, 'a pane in the Q-live-007 workspace')
local serr7 = act('pane.send_input', { pane_id = p7, text = ROOT .. '/tests/fixtures/fake_waiting_agent.sh',
  keys = { 'Enter' } })
if serr7 then
  die('pane.send_input (start the fake waiting agent): ' .. serr7.code .. ': ' .. serr7.message)
end
local function agent7(snap)
  local pane, agent
  for _, pp in ipairs(snap.panes) do
    if pp.pane_id == p7 then
      pane = pp
    end
  end
  for _, a in ipairs(snap.agents) do
    if a.pane_id == p7 then
      agent = a
    end
  end
  return pane, agent
end
local seq_idle
wait(function()
  local pp, a = agent7(snapshot())
  -- An idle agent whose pane is not focused shows as done (Q-live-006).
  if pp and (pp.agent_status == 'idle' or pp.agent_status == 'done') and a and type(a.completion_seq) == 'number' then
    seq_idle = a.state_change_seq
    -- A later idle -> done keeps the turn's completion_seq (R2), so only
    -- an idle agent must show them equal.
    if pp.agent_status == 'idle' and a.completion_seq ~= a.state_change_seq then
      die('completion_seq ' .. a.completion_seq .. ' differs from state_change_seq ' .. seq_idle)
    end
    return true
  end
end, 10000, 'the fake agent finishes its turn with a completion_seq')
local text7
wait(function()
  local done, e, t
  herdr.read_pane(p7, 'visible', nil, function(err, tx)
    done, e, t = true, err, tx
  end)
  wait(function()
    return done
  end, 5000, 'pane.read')
  if e then
    die('pane.read: ' .. e)
  end
  text7 = t
  return t:find('Should I start with the tests?', 1, true) ~= nil
end, 5000, 'the question in pane.read (visible)')
local wp = require('specforge.adapters.generic').read_waiting(vim.split(text7, '\n', { plain = true }))
if not wp.waiting or not wp.question:find('Should I start with the tests?', 1, true) then
  die('the generic adapter does not read the question as waiting: ' .. vim.inspect(wp))
end
-- Feature 007 amendment (R14): the check before sending finds the question
-- in the real pane.read text.
if not require('specforge.inbox').on_screen('I finished the implementation. Should I start with the tests?',
    vim.split(text7, '\n', { plain = true })) then
  die('inbox.on_screen does not find the question in pane.read: ' .. vim.inspect(text7))
end
local prompt7 = raw_sync('agent.prompt', { target = p7, text = 'hello' })
if error_code(prompt7) ~= 'agent_not_ready' then
  die('agent.prompt on a waiting agent: expected agent_not_ready, got ' .. vim.inspect(prompt7))
end
local REPLY7 = 'Yes, continue with the next task in tasks.md.'
local rerr7 = act('pane.send_input', { pane_id = p7, text = REPLY7, keys = { 'Enter' } })
if rerr7 then
  die('pane.send_input (reply): ' .. rerr7.code .. ': ' .. rerr7.message)
end
wait(function()
  local done, t
  herdr.read_pane(p7, 'visible', nil, function(_, tx)
    done, t = true, tx
  end)
  wait(function()
    return done
  end, 5000, 'pane.read')
  return t and t:find('GOT:[' .. REPLY7 .. ']', 1, true) ~= nil
end, 5000, 'the reply on the screen')
wait(function()
  local _, a = agent7(snapshot())
  return a and a.state_change_seq > seq_idle
end, 5000, 'the agent works again (state_change_seq up)')
io.stdout:write('herdr_live: Q-live-007 ok\n')

-- Q-live-008 (Feature 008): text sent with no keys waits on the prompt
-- line and is not run (the start line is typed, never submitted).
local dir8 = LIVE_TMP .. '/q8'
vim.fn.mkdir(dir8, 'p')
dir8 = uv.fs_realpath(dir8)
sh({ 'herdr', 'workspace', 'create', '--cwd', dir8, '--no-focus' })
local p8
wait(function()
  for _, pp in ipairs(snapshot().panes) do
    local cwd = pp.foreground_cwd or pp.cwd
    if cwd and (uv.fs_realpath(cwd) or cwd) == dir8 then
      p8 = pp.pane_id
      return true
    end
  end
end, 5000, 'a pane in the Q-live-008 workspace')
local function read8()
  local done, e, t
  herdr.read_pane(p8, 'visible', nil, function(err, tx)
    done, e, t = true, err, tx
  end)
  wait(function()
    return done
  end, 5000, 'pane.read')
  if e then
    die('pane.read: ' .. e)
  end
  return t or ''
end
wait(function()
  return vim.trim(read8()) ~= ''
end, 10000, 'the shell prompt in the Q-live-008 pane')
vim.wait(1000) -- a real shell needs a moment before it takes input
local PROBE8 = 'sf-008-probe'
local ierr8 = act('pane.send_input', { pane_id = p8, text = 'echo ' .. PROBE8 })
if ierr8 then
  die('pane.send_input (no keys): ' .. ierr8.code .. ': ' .. ierr8.message)
end
wait(function()
  return read8():find('echo ' .. PROBE8, 1, true) ~= nil
end, 5000, 'the text on the prompt line')
vim.wait(1000)
for _, l in ipairs(vim.split(read8(), '\n', { plain = true })) do
  if vim.trim(l) == PROBE8 then
    die('text sent with no keys was run: ' .. vim.inspect(read8()))
  end
end
io.stdout:write('herdr_live: Q-live-008 ok\n')

---------------------------------------------------------------------------
-- Q-live-012: a Herdr-app agent read from herdr-core (Feature 012). Runs
-- only when tests/herdr_live.sh found hc and isolated it (HC_SESSION=sfq012,
-- a temporary XDG_RUNTIME_DIR); the maintainer's core is never reached.
---------------------------------------------------------------------------
if os.getenv('LIVE_HC') == '1' then
  local hcore = require('specforge.hcore')
  local HCSOCK = hcore.socket_path()
  if HCSOCK:sub(1, #LIVE_TMP) ~= LIVE_TMP then
    die('refusing to run Q-live-012: herdr-core socket is not the isolated one: ' .. HCSOCK)
  end
  local REPO = LIVE_TMP .. '/q012'
  local function put(path, text)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    vim.fn.writefile(vim.split(text, '\n', { plain = true }), path)
  end
  put(REPO .. '/.specify/init-options.json', '{"feature_numbering": "sequential"}')
  put(REPO .. '/.specify/memory/constitution.md', '# Constitution')
  put(REPO .. '/specs/001-x/spec.md', '# Spec 001-x')
  sh({ 'git', '-C', REPO, 'init', '-q' })
  sh({ 'git', '-C', REPO, 'add', '.' })
  sh({ 'git', '-C', REPO, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', 'commit', '-q', '-m', 'init' })
  REPO = uv.fs_realpath(REPO)
  vim.cmd('runtime plugin/specforge.lua')
  assert(require('specforge.registry').add(REPO))
  local dashboard = require('specforge.dashboard')
  local inbox = require('specforge.inbox')
  local S = dashboard._state
  dashboard.APP_POLL_MS = 300
  local opened
  dashboard.open(function()
    opened = true
  end)
  wait(function()
    return opened
  end, 8000, 'dashboard open')
  vim.wait(1000) -- three polls
  if uv.fs_stat(HCSOCK) then
    die('Q-live-012: a dashboard poll started herdr-core (socket ' .. HCSOCK .. ')')
  end
  local agent = LIVE_TMP .. '/q012-agent.sh'
  put(agent, table.concat({
    [[printf '\033]7501;state=working:app=fake-agent\033\\']],
    'sleep 3',
    [[printf '\033]7501;state=blocked:app=fake-agent\033\\']],
    'sleep 60',
  }, '\n'))
  local started = vim.json.decode(sh({ 'hc', 'run', '--bg', '--json', '--no-parent', '--cwd', REPO,
    '--label', 'specforge_feature=001-x', '--', 'sh', agent }))
  local addr = started.address
  local function shown()
    S.expanded['p:' .. REPO] = true
    S.expanded['f:' .. REPO .. '\0' .. '001-x'] = true
    dashboard._render()
    return table.concat(vim.api.nvim_buf_get_lines(S.buf, 0, -1, false), '\n')
  end
  local row = 'Agent fake-agent (pane app:' .. addr .. ')  '
  local ok, err = pcall(function()
    wait(function()
      return shown():find(row .. 'working · app', 1, true) ~= nil
    end, 8000, 'the app agent working under 001-x\n' .. shown())
    wait(function()
      return shown():find(row .. 'blocked · app', 1, true) ~= nil
    end, 8000, 'the app agent blocked under 001-x\n' .. shown())
    if not shown():find('001%-x  .- · agents: 1 blocked') then
      die('Q-live-012: 001-x does not count the app agent\n' .. shown())
    end
    for _, it in ipairs(inbox.items()) do
      if it.pane_id == 'app:' .. addr then
        die('Q-live-012: the app agent is in the inbox')
      end
    end
  end)
  dashboard.close()
  vim.system({ 'hc', 'kill', addr }):wait()
  if not ok then
    die(tostring(err))
  end
  io.stdout:write('herdr_live: Q-live-012 ok\n')
else
  io.stdout:write('herdr_live: Q-live-012 skipped (hc not installed)\n')
end

io.stdout:write('herdr_live: ok (' .. version .. ')\n')
os.exit(0)
