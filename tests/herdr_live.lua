-- Q-live boundary check, run by tests/herdr_live.sh against an isolated
-- headless Herdr server (HOME and HERDR_SOCKET_PATH point at a temporary
-- folder). Re-verifies the contract: ping, snapshot shape, cwd, tokens,
-- agent events, events_lost and pane.focus (004), the action methods of
-- Feature 005 (Q-live-005), and pane.read and pane.send_input with a
-- line-reading fake agent (Q-live-006), and a finished turn that asks
-- something, read and replied to (Q-live-007), and text sent with no keys
-- that waits unsubmitted (Q-live-008), the first pane decision of A on a
-- plain-git worktree's workspace (Q-live-017, Feature 017), and a Herdr-app agent read from an
-- isolated herdr-core (Q-live-012, Feature 012), and the Herdr TUI plugin
-- linked into the isolated HOME (Q-live-014, Feature 014), finding the
-- project from the focused pane's folder and the message popup (Q-live-015,
-- Feature 015), herdr.refresh() re-subscribing and re-reading (Q-live-016,
-- Feature 016) and, in the Q-live-014 session, a SpecForge tab's Neovim
-- getting FocusGained when its tab is shown again (Q4, Feature 016), and
-- tab numbers and labels in the snapshot, before and after `tab rename`
-- (Q-live-019, Feature 019).
-- Exits nonzero on failure.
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

-- Q-live-016 (Feature 016, research R4): the held snapshot follows an agent
-- event, and herdr.refresh() starts a new subscription and leaves the held
-- snapshot equal to a fresh read.
do
  local states = {}
  herdr.start(function(st)
    states[#states + 1] = st
  end)
  local function held(id)
    local st = states[#states]
    if not st or st.status ~= 'live' or not st.snapshot then
      return nil
    end
    for _, a in ipairs(st.snapshot.agents) do
      if a.pane_id == id then
        return a.agent_status
      end
    end
  end
  local function report(state)
    raw('pane.report_agent', { pane_id = pane_id, source = 'specforge-live', agent = 'claude', state = state },
      function(rerr, line)
        if rerr or (line and line:find('"error"')) then
          die('Q-live-016: pane.report_agent: ' .. tostring(rerr or line))
        end
      end)
  end
  wait(function()
    return herdr.status() == 'live' and herdr._sub() ~= nil
  end, 5000, 'Q-live-016: live with a subscription')
  report('blocked')
  wait(function()
    return held(pane_id) == 'blocked'
  end, 5000, 'Q-live-016: the event updates the held snapshot (blocked)')
  report('working')
  wait(function()
    return held(pane_id) == 'working'
  end, 5000, 'Q-live-016: the event updates the held snapshot (working)')
  local old_sub, n = herdr._sub(), #states
  herdr.refresh()
  wait(function()
    return #states > n and herdr._sub() ~= old_sub and herdr._sub() ~= nil
  end, 5000, 'Q-live-016: refresh() re-subscribed and read again')
  local function agent_states(snap)
    local out = {}
    for _, a in ipairs(snap.agents) do
      out[a.pane_id] = a.agent_status
    end
    return out
  end
  local fresh = snapshot()
  if not vim.deep_equal(agent_states(states[#states].snapshot), agent_states(fresh)) then
    die('Q-live-016: the held snapshot differs from a fresh read: ' .. vim.inspect({
      held = agent_states(states[#states].snapshot), fresh = agent_states(fresh) }))
  end
  herdr.stop()
end
io.stdout:write('herdr_live: Q-live-016 ok\n')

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

-- Q-live-017 (Feature 017, research R5): worktree.open returns the root
-- pane of a plain-git worktree; once its shell is ready the first pane
-- decision reuses it; unsubmitted text and a running command each make it
-- add a tab instead; and what agent.start does with text typed at the
-- prompt is printed for research.md.
do
  local workspaces = require('specforge.workspaces')
  local repo17 = LIVE_TMP .. '/repo17'
  vim.fn.mkdir(repo17, 'p')
  repo17 = uv.fs_realpath(repo17)
  sh({ 'git', '-C', repo17, 'init', '-q', '-b', 'main' })
  sh({ 'git', '-C', repo17, '-c', 'user.email=t@example.invalid', '-c', 'user.name=t', '-c', 'commit.gpgsign=false',
    'commit', '-q', '--allow-empty', '-m', 'init' })
  local wt17 = LIVE_TMP .. '/repo17.worktrees/017-live'
  sh({ 'git', '-C', repo17, 'worktree', 'add', '-q', '-b', '017-live', wt17 })
  wt17 = uv.fs_realpath(wt17)
  local oerr17, opened17 = act('worktree.open', { cwd = repo17, path = wt17, label = '017-live', focus = false })
  if oerr17 then
    die('Q-live-017: worktree.open: ' .. oerr17.code .. ': ' .. tostring(oerr17.message))
  end
  local ws17 = type(opened17.workspace) == 'table' and opened17.workspace.workspace_id
  local p17 = type(opened17.root_pane) == 'table' and opened17.root_pane.pane_id
  if type(ws17) ~= 'string' or type(p17) ~= 'string' then
    die('Q-live-017: worktree_opened without workspace.workspace_id or root_pane.pane_id')
  end
  if type(opened17.already_open) ~= 'boolean' then
    die('Q-live-017: worktree_opened without already_open')
  end
  local function read17()
    local done, e, t
    herdr.read_pane(p17, 'visible', nil, function(err, tx)
      done, e, t = true, err, tx
    end)
    wait(function()
      return done
    end, 5000, 'Q-live-017: pane.read')
    if e then
      die('Q-live-017: pane.read: ' .. tostring(e))
    end
    return t or ''
  end
  local function decide()
    local d
    workspaces._first_pane(ws17, function(x)
      d = x
    end)
    wait(function()
      return d ~= nil
    end, 8000, 'Q-live-017: first pane decision')
    return d
  end
  local function at_prompt(what)
    wait(function()
      return workspaces._prompt_ready(read17())
    end, 15000, 'Q-live-017: a shell prompt (' .. what .. '); screen: ' .. vim.inspect(read17()))
    vim.wait(1000) -- a real shell needs a moment before it takes input
  end
  -- (a) the new workspace's first pane is an idle, empty shell.
  at_prompt('new workspace')
  local d = decide()
  if not d.reuse or d.pane_id ~= p17 then
    die('Q-live-017 (a): expected reuse of ' .. p17 .. ', got ' .. vim.inspect(d) .. '\nscreen: ' .. vim.inspect(read17()))
  end
  -- (b) unsubmitted text at the prompt: check 4 fails.
  local ierr = act('pane.send_input', { pane_id = p17, text = 'echo hi' })
  if ierr then
    die('Q-live-017: pane.send_input (no keys): ' .. ierr.code)
  end
  wait(function()
    return read17():find('echo hi', 1, true) ~= nil
  end, 5000, 'Q-live-017: the typed text on the prompt line')
  d = decide()
  if d.reuse or d.reason ~= 'text is typed at the prompt or the prompt is not recognised' then
    die('Q-live-017 (b): expected the typed-text reason, got ' .. vim.inspect(d))
  end
  -- (d) agent.start with text typed at the prompt (an agent kind that is not
  -- installed here, so nothing real starts): record what Herdr does.
  local aerr17 = act('agent.start', { name = 'kiro-017', kind = 'kiro', args = {}, pane_id = p17, timeout_ms = 5000 })
  vim.wait(1500)
  local lines17 = vim.tbl_filter(function(l)
    return vim.trim(l) ~= ''
  end, vim.split(read17(), '\n', { plain = true }))
  io.stdout:write(string.format('herdr_live: Q-live-017 agent.start with typed text: %s; screen ends: %s\n',
    aerr17 and (tostring(aerr17.code) .. ': ' .. herdr._one_line(tostring(aerr17.message))) or 'ok (started)',
    vim.inspect(vim.list_slice(lines17, math.max(1, #lines17 - 2)))))
  -- Back to an empty prompt: submit whatever is on the line (harmless).
  local kerr = act('pane.send_input', { pane_id = p17, text = '', keys = { 'Enter' } })
  if kerr then
    die('Q-live-017: pane.send_input (Enter): ' .. kerr.code)
  end
  at_prompt('after Enter')
  -- (c) a running command: check 3 fails.
  local serr17 = act('pane.send_input', { pane_id = p17, text = 'sleep 30', keys = { 'Enter' } })
  if serr17 then
    die('Q-live-017: pane.send_input (sleep): ' .. serr17.code)
  end
  vim.wait(1500)
  d = decide()
  if d.reuse or d.reason ~= 'a command is running' then
    die('Q-live-017 (c): expected "a command is running", got ' .. vim.inspect(d))
  end
end
io.stdout:write('herdr_live: Q-live-017 ok\n')

-- Q-live-019 (Feature 019, research R3): the snapshot's tabs[] carry a
-- number and a label; a new tab's label is its number; `tab rename` changes
-- the label and keeps the number. The fields of a tab entry are printed
-- (pane_count gives the dashboard's "k panes").
do
  local dir19 = LIVE_TMP .. '/q019'
  vim.fn.mkdir(dir19, 'p')
  sh({ 'herdr', 'workspace', 'create', '--cwd', dir19, '--label', 'q019' })
  local ws19
  wait(function()
    ws19 = find_ws(function(w)
      return w.label == 'q019'
    end)
    return ws19 ~= nil
  end, 5000, 'Q-live-019: workspace q019')
  local function tabs19()
    local out = {}
    for _, t in ipairs(snapshot().tabs or {}) do
      if t.workspace_id == ws19.workspace_id then
        out[#out + 1] = t
      end
    end
    return out
  end
  local before = #tabs19()
  sh({ 'herdr', 'tab', 'create', '--workspace', ws19.workspace_id })
  local new19
  wait(function()
    local list = tabs19()
    if #list <= before then
      return false
    end
    for _, t in ipairs(list) do
      if not new19 or (type(t.number) == 'number' and t.number > new19.number) then
        new19 = t
      end
    end
    return true
  end, 5000, 'Q-live-019: the new tab')
  for _, t in ipairs(tabs19()) do
    if type(t.number) ~= 'number' or type(t.label) ~= 'string' then
      die('Q-live-019: a tab without number or label: ' .. vim.inspect(t))
    end
  end
  if new19.label ~= tostring(new19.number) then
    die('Q-live-019: a new tab is labelled by its number, got ' .. vim.inspect(new19))
  end
  local keys = vim.tbl_keys(new19)
  table.sort(keys)
  io.stdout:write('herdr_live: Q-live-019 tab fields: ' .. table.concat(keys, ', ') .. '\n')
  sh({ 'herdr', 'tab', 'rename', new19.tab_id, 'stats impl' })
  local renamed
  wait(function()
    for _, t in ipairs(tabs19()) do
      if t.tab_id == new19.tab_id and t.label == 'stats impl' then
        renamed = t
      end
    end
    return renamed ~= nil
  end, 5000, 'Q-live-019: the renamed label')
  if renamed.number ~= new19.number then
    die('Q-live-019: rename changed the number: ' .. vim.inspect(renamed))
  end
  sh({ 'herdr', 'workspace', 'close', ws19.workspace_id })
end
io.stdout:write('herdr_live: Q-live-019 ok\n')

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
  local row = 'fake-agent · ' -- Feature 019: name · state · app (no TUI tab, no pane ID)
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

---------------------------------------------------------------------------
-- Q-live-014: the Herdr TUI plugin (Feature 014, contracts/tui-plugin.md).
-- Linked into the isolated HOME only; the maintainer's plugins are never
-- touched. repoA is registered, repoB is not.
---------------------------------------------------------------------------
do
  local CONFIG = assert(os.getenv('XDG_CONFIG_HOME')) .. '/herdr'
  if CONFIG:sub(1, #LIVE_TMP) ~= LIVE_TMP then
    die('refusing to run Q-live-014: Herdr config is not the isolated one: ' .. CONFIG)
  end
  local PLUGINS_JSON, CONFIG_TOML = CONFIG .. '/plugins.json', CONFIG .. '/config.toml'
  local function slurp(path)
    local fh = io.open(path, 'rb')
    if not fh then
      return nil
    end
    local s = fh:read('*a')
    fh:close()
    return s
  end
  local function spit(path, text)
    vim.fn.mkdir(vim.fs.dirname(path), 'p')
    local fh = assert(io.open(path, 'wb'))
    fh:write(text)
    fh:close()
  end
  local function json(args)
    local r = vim.system(args, { text = true }):wait()
    local ok, obj = pcall(vim.json.decode, r.stdout or '')
    if not ok or type(obj) ~= 'table' or type(obj.result) ~= 'table' then
      die(table.concat(args, ' ') .. ': ' .. (r.stdout or '') .. (r.stderr or ''))
    end
    return obj.result
  end
  local function new_repo(name)
    local dir = LIVE_TMP .. '/' .. name
    vim.fn.mkdir(dir, 'p')
    sh({ 'git', '-C', dir, 'init', '-q', '-b', 'main' })
    sh({ 'git', '-C', dir, '-c', 'user.email=t@example.invalid', '-c', 'user.name=t', '-c', 'commit.gpgsign=false',
      'commit', '-q', '--allow-empty', '-m', 'init' })
    return uv.fs_realpath(dir)
  end
  local function real(p)
    return type(p) == 'string' and (uv.fs_realpath(p) or p) or nil
  end
  local function worktree(repo, name)
    local res = json({ 'herdr', 'worktree', 'create', '--cwd', repo, '--branch', name, '--base', 'main',
      '--path', LIVE_TMP .. '/' .. name, '--label', name, '--no-focus' })
    return res.workspace.workspace_id
  end
  --- Invoke specforge.open with ws focused, and wait until the action ends.
  --- Returns the finished log entries, in order (Q-live-015 reads stdout).
  local function invoke(ws, n)
    sh({ 'herdr', 'workspace', 'focus', ws })
    local ids = {}
    local procs = {}
    for i = 1, n or 1 do
      procs[i] = vim.system({ 'herdr', 'plugin', 'action', 'invoke', 'specforge.open' }, { text = true })
    end
    for i, pr in ipairs(procs) do
      local r = pr:wait()
      local ok, obj = pcall(vim.json.decode, r.stdout or '')
      if not ok or type(obj) ~= 'table' or type(obj.result) ~= 'table' then
        die('plugin action invoke: ' .. (r.stdout or '') .. (r.stderr or ''))
      end
      ids[i] = obj.result.log.log_id
    end
    local logs = {}
    for _, id in ipairs(ids) do
      local log
      wait(function()
        for _, l in ipairs(json({ 'herdr', 'plugin', 'log', 'list', '--plugin', 'specforge' }).logs) do
          if l.log_id == id and l.status ~= 'running' then
            log = l
            return true
          end
        end
      end, 15000, 'specforge.open (' .. id .. ') to finish')
      if log.exit_code ~= 0 then
        die('specforge.open failed: ' .. vim.inspect(log))
      end
      logs[#logs + 1] = log
    end
    return logs
  end
  local function state()
    local s = snapshot()
    local sf = {}
    for _, p in ipairs(s.panes) do
      if p.label == 'SpecForge' then
        sf[#sf + 1] = p
      end
    end
    return s, sf
  end
  local function sf_in(ws)
    local _, sf = state()
    local out = {}
    for _, p in ipairs(sf) do
      if p.workspace_id == ws then
        out[#out + 1] = p
      end
    end
    return out
  end
  --- The main checkout's workspace of repo, from the snapshot.
  --- Without provenance (a fresh workspace), its first pane's cwd decides.
  local function main_ws(repo)
    local s = snapshot()
    for _, w in ipairs(s.workspaces) do
      if type(w.worktree) == 'table' then
        if w.worktree.is_linked_worktree == false and real(w.worktree.checkout_path) == repo then
          return w.workspace_id
        end
      else
        for _, p in ipairs(s.panes) do
          if p.workspace_id == w.workspace_id then
            if real(p.cwd) == repo then
              return w.workspace_id
            end
            break
          end
        end
      end
    end
  end
  --- One SpecForge tab in ws, named SpecForge, holding a live plugin pane.
  local function one_tab(ws, what)
    local s = snapshot()
    local panes = sf_in(ws)
    if #panes ~= 1 then
      die(what .. ': expected one SpecForge pane in ' .. ws .. ', got ' .. vim.inspect(panes))
    end
    for _, t in ipairs(s.tabs) do
      if t.tab_id == panes[1].tab_id and (t.label ~= 'SpecForge' or t.pane_count ~= 1) then
        die(what .. ': the SpecForge tab is ' .. vim.inspect(t))
      end
    end
    local r = vim.system({ 'herdr', 'plugin', 'pane', 'focus', panes[1].pane_id }, { text = true }):wait()
    if not (r.stdout or ''):find('"plugin_id":"specforge"', 1, true) then
      die(what .. ': the SpecForge pane is not the plugin\'s: ' .. (r.stdout or ''))
    end
    return panes[1]
  end

  -- Link, and add the README's key block (US2, FR-004).
  local plugins_before, config_before = slurp(PLUGINS_JSON), slurp(CONFIG_TOML)
  local linked = json({ 'herdr', 'plugin', 'link', ROOT .. '/herdr-plugin' })
  if linked.type ~= 'plugin_linked' or (linked.warnings and #linked.warnings > 0)
    or linked.plugin.min_herdr_version ~= '0.9.5' or not vim.deep_equal(linked.plugin.platforms, { 'macos' }) then
    die('plugin link: ' .. vim.inspect(linked))
  end
  local readme = assert(slurp(ROOT .. '/herdr-plugin/README.md'), 'herdr-plugin/README.md missing')
  local block = readme:match('```toml\n(%[%[keys%.command%]%].-)```')
  if not block then
    die('no [[keys.command]] block in herdr-plugin/README.md')
  end
  local config_with = (config_before or '') .. '\n' .. block
  spit(CONFIG_TOML, config_with)
  local reloaded = json({ 'herdr', 'server', 'reload-config' })
  if reloaded.status ~= 'applied' or (reloaded.diagnostics and #reloaded.diagnostics > 0) then
    die('reload-config with the key block: ' .. vim.inspect(reloaded))
  end

  local repoA = new_repo('repoA')
  assert(require('specforge.registry').add(repoA))
  local wA = json({ 'herdr', 'workspace', 'create', '--cwd', repoA, '--label', 'repoA', '--no-focus' })
    .workspace.workspace_id
  local wA1 = worktree(repoA, 'repoA-001')

  -- 1. From the linked worktree: the tab opens in the main checkout's workspace.
  invoke(wA1)
  local s1 = snapshot()
  if s1.focused_workspace_id ~= wA then
    die('specforge.open did not focus repoA\'s workspace: ' .. tostring(s1.focused_workspace_id))
  end
  local first = one_tab(wA, 'first press')
  if real(first.cwd) ~= repoA then
    die('the SpecForge pane does not run in repoA: ' .. tostring(first.cwd))
  end
  if #sf_in(wA1) ~= 0 then
    die('a SpecForge tab opened in the linked worktree\'s workspace')
  end

  -- 2. Again: the same pane, the same process (G1, G2).
  invoke(wA1)
  local again = one_tab(wA, 'second press')
  if again.pane_id ~= first.pane_id or again.terminal_id ~= first.terminal_id then
    die('the second press did not return to the same pane: ' .. vim.inspect({ first, again }))
  end
  local s2 = snapshot()
  if s2.focused_workspace_id ~= wA or s2.focused_tab_id ~= again.tab_id then
    die('the second press did not focus the SpecForge tab: ' .. tostring(s2.focused_workspace_id) .. ' '
      .. tostring(s2.focused_tab_id))
  end

  -- 3. FR-008: the isolated HOME has no SpecForge, so the pane says so.
  local screen = ''
  if not vim.wait(10000, function()
    screen = sh({ 'herdr', 'pane', 'read', first.pane_id, '--source', 'visible' })
    return screen:find('SpecForge is not installed in this Neovim', 1, true) ~= nil
  end, 200) then
    die('no "not installed" message in the SpecForge pane:\n' .. screen)
  end

  -- 3b. D4: after an unlink and relink, Herdr forgets the pane's ownership,
  -- but the live pane keeps its terminal_id: it is shown again, not closed.
  json({ 'herdr', 'plugin', 'unlink', 'specforge' })
  json({ 'herdr', 'plugin', 'link', ROOT .. '/herdr-plugin' })
  invoke(wA1)
  local relinked = sf_in(wA)
  if #relinked ~= 1 or relinked[1].pane_id ~= first.pane_id or relinked[1].terminal_id ~= first.terminal_id then
    die('after a relink the live SpecForge pane was not kept: ' .. vim.inspect(relinked))
  end
  local s3 = snapshot()
  if s3.focused_workspace_id ~= wA or s3.focused_tab_id ~= first.tab_id then
    die('after a relink the SpecForge tab was not shown')
  end

  -- 4. Two presses at once: one tab (the R3 lock). Close it first.
  sh({ 'herdr', 'tab', 'close', first.tab_id })
  wait(function()
    return #sf_in(wA) == 0
  end, 5000, 'the SpecForge tab to close')
  invoke(wA1, 2)
  vim.wait(500)
  one_tab(wA, 'two presses at once')

  -- 5. The main workspace closed: it is recreated, with one tab. Herdr closes
  -- a main workspace only with its linked worktrees (--group), so repoA-001
  -- is reopened as a plain workspace, which may have no worktree provenance.
  sh({ 'herdr', 'workspace', 'close', wA, '--group' })
  wait(function()
    return not main_ws(repoA)
  end, 5000, 'repoA\'s workspace to close')
  wA1 = json({ 'herdr', 'workspace', 'create', '--cwd', LIVE_TMP .. '/repoA-001', '--label', 'repoA-001',
    '--no-focus' }).workspace.workspace_id
  invoke(wA1)
  local wA2
  wait(function()
    wA2 = main_ws(repoA)
    return wA2
  end, 5000, 'repoA\'s workspace recreated')
  one_tab(wA2, 'recreated workspace')

  -- 6. Outside Git: nothing is created (FR-009).
  local plain = LIVE_TMP .. '/q014-plain'
  vim.fn.mkdir(plain, 'p')
  local wP = json({ 'herdr', 'workspace', 'create', '--cwd', plain, '--no-focus' }).workspace.workspace_id
  local before = snapshot()
  invoke(wP)
  local after = snapshot()
  if #after.workspaces ~= #before.workspaces or #after.tabs ~= #before.tabs then
    die('specforge.open outside Git created a workspace or tab')
  end

  -- 7. An unregistered repository: the focused workspace, nothing else (FR-009).
  local repoB = new_repo('repoB')
  local wB1 = worktree(repoB, 'repoB-001')
  -- herdr worktree create opens repoB's own workspace too; it stays as it is.
  local nws, wB = #snapshot().workspaces, main_ws(repoB)
  invoke(wB1)
  one_tab(wB1, 'unregistered repoB')
  if #snapshot().workspaces ~= nws or main_ws(repoB) ~= wB or (wB and #sf_in(wB) > 0) then
    die('specforge.open touched another workspace for unregistered repoB: ' .. vim.inspect(snapshot().workspaces))
  end
  if snapshot().focused_workspace_id ~= wB1 then
    die('specforge.open moved focus away from repoB-001')
  end

  -- 8. After a server restart, the restored leftover tab is replaced (R12).
  sh({ 'herdr', 'server', 'stop' })
  wait(function()
    return not uv.fs_stat(SOCK)
  end, 10000, 'the server to stop')
  vim.system({ 'herdr', 'server' }, { detach = true, stdout = false, stderr = false })
  wait(function()
    return uv.fs_stat(SOCK) ~= nil
  end, 10000, 'the server to start again')
  local wA3, wA1r
  local restored = vim.wait(10000, function()
    wA3 = main_ws(repoA)
    local w = find_ws(function(w)
      return w.label == 'repoA-001'
    end)
    wA1r = w and w.workspace_id
    return wA3 and wA1r and #sf_in(wA3) == 1
  end, 100)
  if not restored then
    local rs = snapshot()
    die('the session was not restored with its leftover SpecForge pane: ' .. vim.inspect({ main = wA3,
      linked = wA1r, workspaces = rs.workspaces, panes = vim.tbl_map(function(p)
        return { p.pane_id, p.label, p.cwd }
      end, rs.panes) }))
  end
  local leftover = sf_in(wA3)[1]
  invoke(wA1r)
  local fresh = one_tab(wA3, 'after a restart')
  if fresh.pane_id == leftover.pane_id then
    die('the leftover pane was kept after a restart')
  end

  -------------------------------------------------------------------------
  -- Q-live-015: the project from the focused pane's folder, and the message
  -- popup (Feature 015, specs/015-specforge-pane-revinements/contracts/
  -- tui-plugin.md). Runs on the restarted server, before the unlink.
  -------------------------------------------------------------------------
  do
    --- A workspace in LIVE_TMP/<name>, outside Git. Returns its ID, its first
    --- pane's ID and its folder.
    local function plain_ws(name)
      local dir = LIVE_TMP .. '/' .. name
      vim.fn.mkdir(dir, 'p')
      dir = uv.fs_realpath(dir)
      local ws = json({ 'herdr', 'workspace', 'create', '--cwd', dir, '--label', name, '--no-focus' })
        .workspace.workspace_id
      local pane
      wait(function()
        for _, p in ipairs(snapshot().panes) do
          if p.workspace_id == ws then
            pane = p.pane_id
            return true
          end
        end
      end, 5000, 'a pane in ' .. name)
      return ws, pane, dir
    end
    --- Research R2: the shell reports `reported` with OSC 7, then cds into
    --- dir. Herdr's recorded folder stays `reported`; only foreground_cwd
    --- follows.
    local function stale_cd(pane, reported, dir)
      sh({ 'herdr', 'pane', 'send-text', pane, "printf '\\033]7;file://localhost" .. reported .. "\\007'" })
      sh({ 'herdr', 'pane', 'send-keys', pane, 'Enter' })
      sh({ 'herdr', 'pane', 'send-text', pane, "cd '" .. dir .. "'" })
      sh({ 'herdr', 'pane', 'send-keys', pane, 'Enter' })
      wait(function()
        for _, p in ipairs(snapshot().panes) do
          if p.pane_id == pane then
            return real(p.foreground_cwd) == dir and real(p.cwd) == reported
          end
        end
      end, 5000, 'pane ' .. pane .. ' in ' .. dir .. ' with a stale recorded folder ' .. reported)
    end
    local function stdout(logs)
      local out = {}
      for _, l in ipairs(logs) do
        out[#out + 1] = type(l.stdout) == 'string' and l.stdout or ''
      end
      return table.concat(out, '\n')
    end
    local function has(text, want, what)
      if not text:find(want, 1, true) then
        die(what .. ': the log has no "' .. want .. '":\n' .. text)
      end
    end

    -- Case 1 (US1, SC-001): a general workspace, the pane cd'd into
    -- registered repoA: repoA's tab, in repoA's main workspace.
    for _, p in ipairs(sf_in(main_ws(repoA))) do
      sh({ 'herdr', 'tab', 'close', p.tab_id })
    end
    wait(function()
      return #sf_in(main_ws(repoA)) == 0
    end, 5000, 'repoA\'s SpecForge tab to close')
    local wG, pG, dG = plain_ws('q015-general')
    stale_cd(pG, dG, repoA)
    local log1 = stdout(invoke(wG))
    local mA = main_ws(repoA)
    local tab1 = one_tab(mA, 'case 1')
    if snapshot().focused_workspace_id ~= mA then
      die('case 1: repoA\'s workspace is not focused')
    end
    has(log1, 'source pane', 'case 1')
    invoke(wG)
    if one_tab(mA, 'case 1, again').pane_id ~= tab1.pane_id then
      die('case 1: the second press did not reuse the SpecForge tab')
    end

    -- Case 2 (FR-004): unregistered repoB: a tab in the focused workspace,
    -- starting in repoB, and no workspace created.
    local wU, pU, dU = plain_ws('q015-unregistered')
    stale_cd(pU, dU, repoB)
    local nws, mB = #snapshot().workspaces, main_ws(repoB)
    invoke(wU)
    local tab2 = one_tab(wU, 'case 2')
    if real(tab2.cwd) ~= repoB then
      die('case 2: the SpecForge pane does not start in repoB: ' .. tostring(tab2.cwd))
    end
    if #snapshot().workspaces ~= nws or (mB and #sf_in(mB) > 0) then
      die('case 2: specforge.open touched another workspace for unregistered repoB')
    end

    -- Case 3 (US2, FR-002, SC-002): a workspace in registered repoC, the pane
    -- cd'd into repoB: workspace_cwd (candidate 2) decides.
    local repoC = new_repo('repoC')
    assert(require('specforge.registry').add(repoC))
    local wC = json({ 'herdr', 'workspace', 'create', '--cwd', repoC, '--label', 'repoC', '--no-focus' })
      .workspace.workspace_id
    local pC
    wait(function()
      for _, p in ipairs(snapshot().panes) do
        if p.workspace_id == wC then
          pC = p.pane_id
          return true
        end
      end
    end, 5000, 'a pane in repoC')
    for _, w in ipairs(snapshot().workspaces) do
      if w.workspace_id == wC and w.worktree ~= nil then
        die('case 3: repoC\'s workspace has a worktree record, so candidate 2 is not tested: '
          .. vim.inspect(w.worktree))
      end
    end
    stale_cd(pC, repoC, repoB)
    local _, sf_before = state()
    local log3 = stdout(invoke(wC))
    one_tab(wC, 'case 3')
    local _, sf_after = state()
    if #sf_after ~= #sf_before + 1 then
      die('case 3: expected one new SpecForge pane, got ' .. (#sf_after - #sf_before))
    end
    has(log3, 'source workspace', 'case 3')
    has(log3, 'root ' .. repoC, 'case 3')

    -- Case 4 (US1 scenario 3): the pane in repoA's linked worktree: the root
    -- is the main checkout.
    local wt_dir = uv.fs_realpath(LIVE_TMP .. '/repoA-001')
    if not wt_dir then
      die('case 4: repoA-001 is missing')
    end
    local wW, pW, dW = plain_ws('q015-worktree')
    stale_cd(pW, dW, wt_dir)
    invoke(wW)
    one_tab(main_ws(repoA), 'case 4')
    if #sf_in(wW) ~= 0 then
      die('case 4: a SpecForge tab opened in the general workspace')
    end

    -- Case 6 (dogfooding D2): repoC's workspace has no worktree record and
    -- its first pane has moved out of repoC. Its live SpecForge tab still
    -- marks it as repoC's: no second workspace is created.
    local dMoved = uv.fs_realpath(LIVE_TMP) .. '/q015-moved'
    vim.fn.mkdir(dMoved, 'p')
    stale_cd(pC, dMoved, dMoved)
    stale_cd(pG, dG, repoC)
    local n6 = #snapshot().workspaces
    local log6 = stdout(invoke(wG))
    one_tab(wC, 'case 6')
    if #snapshot().workspaces ~= n6 then
      die('case 6: a second workspace was created for repoC:\n' .. log6)
    end
    has(log6, 'main workspace from our pane', 'case 6')

    -- Case 7 (Review 1 B1): a tab opened in a general workspace while repoD
    -- was unregistered (FR-004) must not win, once repoD is registered,
    -- over repoD's own workspace.
    local repoD = new_repo('repoD')
    local wDg, pDg, dDg = plain_ws('q015-before-register')
    stale_cd(pDg, dDg, repoD)
    invoke(wDg)
    one_tab(wDg, 'case 7, unregistered')
    assert(require('specforge.registry').add(repoD))
    local wD = json({ 'herdr', 'workspace', 'create', '--cwd', repoD, '--label', 'repoD', '--no-focus' })
      .workspace.workspace_id
    wait(function()
      for _, p in ipairs(snapshot().panes) do
        if p.workspace_id == wD and real(p.cwd) == repoD then
          return true
        end
      end
    end, 5000, 'a pane in repoD')
    local n7 = #snapshot().workspaces
    local log7 = stdout(invoke(wD))
    one_tab(wD, 'case 7, registered')
    if #snapshot().workspaces ~= n7 or snapshot().focused_workspace_id ~= wD then
      die('case 7: repoD\'s own workspace was not used:\n' .. log7)
    end
    if #sf_in(wDg) ~= 1 then
      die('case 7: the earlier tab in the general workspace changed')
    end

    -- Case 5 (US3, FR-006, SC-004): neither folder in Git: nothing is
    -- created, and the message popup opens and waits for a key.
    local wN, pN, dN = plain_ws('q015-none')
    vim.fn.mkdir(LIVE_TMP .. '/q015-elsewhere', 'p')
    local dE = uv.fs_realpath(LIVE_TMP .. '/q015-elsewhere')
    stale_cd(pN, dN, dE)
    local b5 = snapshot()
    local log5 = stdout(invoke(wN))
    local a5 = snapshot()
    if #a5.workspaces ~= #b5.workspaces or #a5.tabs ~= #b5.tabs or #a5.panes ~= #b5.panes then
      die('case 5: specforge.open outside Git changed the session')
    end
    has(log5, 'stopped: Open SpecForge from a folder inside a Git repository', 'case 5')
    has(log5, 'notification not shown: disabled', 'case 5')
    has(log5, 'popup ok', 'case 5')
    has(log5, 'no root:', 'case 5')
    has(log5, 'workspace ' .. dN .. ' (not in Git)', 'case 5')
    has(log5, 'pane ' .. dE .. ' (not in Git)', 'case 5')
    -- The popup has no pane ID; a second one is refused while it waits.
    local busy = vim.system({ 'herdr', 'plugin', 'pane', 'open', '--plugin', 'specforge', '--entrypoint', 'message' },
      { text = true }):wait()
    if not ((busy.stdout or '') .. (busy.stderr or '')):find('ui_busy', 1, true) then
      die('case 5: the message popup is not waiting for a key: ' .. (busy.stdout or '') .. (busy.stderr or ''))
    end
    io.stdout:write('herdr_live: Q-live-015 ok\n')
  end

  -- Q4 (Feature 016, research R3): showing a SpecForge tab again gives its
  -- Neovim FocusGained, with a TUI client attached as in real use. The
  -- pane's Neovim is not --clean, so an init.lua in the isolated
  -- XDG_CONFIG_HOME records VimEnter and FocusGained.
  do
    local nvim_init = assert(os.getenv('XDG_CONFIG_HOME')) .. '/nvim/init.lua'
    if nvim_init:sub(1, #LIVE_TMP) ~= LIVE_TMP then
      die('refusing to run Q4: Neovim config is not the isolated one: ' .. nvim_init)
    end
    local marker = LIVE_TMP .. '/focus-marker'
    spit(nvim_init, string.format([[
vim.api.nvim_create_autocmd('VimEnter', { callback = function() vim.fn.writefile({ 'ready' }, %q, 'a') end })
vim.api.nvim_create_autocmd('FocusGained', { callback = function() vim.fn.writefile({ 'focus' }, %q, 'a') end })
]], marker, marker))
    local wq = main_ws(repoA)
    if not wq then
      die('Q4: no workspace for repoA')
    end
    for _, p in ipairs(sf_in(wq)) do
      sh({ 'herdr', 'tab', 'close', p.tab_id })
    end
    wait(function()
      return #sf_in(wq) == 0
    end, 5000, 'Q4: the old SpecForge tab to close')
    invoke(wq)
    local sfp = one_tab(wq, 'Q4')
    local function marks()
      return table.concat(vim.fn.filereadable(marker) == 1 and vim.fn.readfile(marker) or {}, ' ')
    end
    wait(function()
      return marks():find('ready', 1, true)
    end, 10000, 'Q4: the SpecForge Neovim started with the isolated init.lua')
    -- Herdr forwards pane focus only to a client's view: attach a TUI
    -- client on a pty (as in real use) and tell it its terminal has focus.
    local client = vim.fn.jobstart({ 'herdr' }, { pty = true, width = 120, height = 40,
      on_stdout = function() end })
    if client <= 0 then
      die('Q4: could not start a Herdr client on a pty')
    end
    vim.wait(1500)
    vim.fn.chansend(client, '\27[I')
    local other = json({ 'herdr', 'tab', 'create', '--workspace', wq, '--cwd', repoA, '--label', 'q4-other' })
    local other_tab = other.tab and other.tab.tab_id
    if not other_tab then
      die('Q4: tab create: ' .. vim.inspect(other))
    end
    sh({ 'herdr', 'tab', 'focus', other_tab })
    vim.wait(500)
    vim.fn.writefile({}, marker)
    sh({ 'herdr', 'tab', 'focus', sfp.tab_id })
    local focused = vim.wait(5000, function()
      return marks():find('focus', 1, true) ~= nil
    end, 100)
    vim.fn.jobstop(client)
    if not focused then
      die('Q4: no FocusGained in the SpecForge Neovim when its tab was shown again; apply the fallback of'
        .. ' specs/016-projects-sync-across-tabs/research.md R3 (a 60 s refresh while the dashboard is open)')
    end
    sh({ 'herdr', 'tab', 'close', other_tab })
    os.remove(nvim_init)
    io.stdout:write('herdr_live: Q4 focus ok\n')
  end

  -- 9. Unlink: plugins.json and config.toml as before (SC-003).
  json({ 'herdr', 'plugin', 'unlink', 'specforge' })
  if slurp(CONFIG_TOML) ~= config_with then
    die('config.toml changed while the plugin was linked')
  end
  if config_before then
    spit(CONFIG_TOML, config_before)
  else
    os.remove(CONFIG_TOML)
  end
  json({ 'herdr', 'server', 'reload-config' })
  -- Herdr writes [] once a plugin was linked; a missing file is the same
  -- empty plugin list.
  local function plugin_list(text)
    local ok, v = pcall(vim.json.decode, text or '[]')
    return ok and v or text
  end
  local plugins_after = slurp(PLUGINS_JSON)
  local pb, pa = plugin_list(plugins_before), plugin_list(plugins_after)
  local empty = function(v)
    return type(v) == 'table' and next(v) == nil
  end
  if not (vim.deep_equal(pb, pa) or (empty(pb) and empty(pa))) then
    die('plugins.json differs after unlink:\nbefore: ' .. tostring(plugins_before) .. '\nafter:  '
      .. tostring(plugins_after))
  end
  io.stdout:write('herdr_live: Q-live-014 ok\n')
end

io.stdout:write('herdr_live: ok (' .. version .. ')\n')
os.exit(0)
