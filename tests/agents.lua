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

local T = dofile(ROOT .. '/tests/support.lua')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local S, SEP, ALL_REQUESTS = T.S, T.SEP, T.ALL_REQUESTS
local registry = require('specforge.registry')
local dashboard = require('specforge.dashboard')
local fail, check, eq, wait_until, test = T.fail, T.check, T.eq, T.wait_until, T.test
local fake_herdr = T.fake_herdr
local write, git, make_checkout, make_worktree, register = T.write, T.git, T.make_checkout, T.make_worktree, T.register
local pane, snapshot, inventory, preserving = T.pane, T.snapshot, T.inventory, T.preserving
local lines, text, has, open_dashboard, expand_all = T.lines, T.text, T.has, T.open_dashboard, T.expand_all
local shows_pane, agent_line = T.shows_pane, T.agent_line -- Feature 019 (R4)
local project_text, feature_text, goto_row, press = T.project_text, T.feature_text, T.goto_row, T.press
local F -- current fake server (stopped by the runner after each test)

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
  eq(place({ pane_token = '004', features = { '004-b', '004-c' } }).reason, 'feature tag "004" names no feature',
    'ambiguous prefix')
  eq(place({ workspace_token = '003' }), { feature = '003-a', source = 'label' }, 'workspace label')
  eq(place({ pane_token = '005', workspace_token = '003' }).feature, '005-c', 'pane label wins')
  eq(place({ pane_token = '999', branch = '005-x' }), { reason = 'feature tag "999" names no feature' },
    'invalid label does not fall through to the branch')
  eq(place({ branch = '005-x' }), { feature = '005-c', source = 'branch' }, 'branch NNN-')
  eq(place({ branch = '005' }), { feature = '005-c', source = 'branch' }, 'branch NNN')
  eq(place({ branch = '009-x', current = 'specs/003-a' }), { feature = '003-a', source = 'current' },
    'branch without feature falls back to current')
  eq(place({ branch = 'main' }).reason, 'no feature tag, branch "main" names no feature, no current feature', 'reason')
  eq(place({}).reason, 'no feature tag, detached HEAD, no current feature', 'detached HEAD')
  eq(place({ current = 'specs/../../etc' }).reason, 'no feature tag, detached HEAD, no current feature',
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
      return has('Herdr 0.9.5 · live · 9 agents: 1 blocked, 5 working, 2 idle, 1 done · 1 outside registered projects')
    end, 5000, 'agents counted\n' .. text())
    expand_all()
    wait_until(function()
      return shows_pane('w6:p1') and has('[by current feature]') and not has('not yet observed')
    end, 5000, 'agents placed\n' .. text())
  end)
  vim.env.HERDR_PANE_ID = nil
  local t = text()
  check(feature_text(P, '004-b'):find('claude · tab ? · blocked  "Keep old summaries?" (agent-reported)  [by tag]', 1, true), t)
  check(feature_text(P, '003-a'):find('codex · tab ? · working  [by tag]', 1, true), 'workspace label\n' .. t)
  check(feature_text(P, '005-c'):find('claude · tab ? · idle  [by tag]', 1, true), 'pane label beats workspace label\n' .. t)
  check(feature_text(Q, '005-c'):find('claude · tab ? · working  [by branch]', 1, true), 'branch\n' .. t)
  check(feature_text(P, '003-a'):find('claude · tab ? · done  [by current feature]', 1, true), 'current, by foreground_cwd\n' .. t)
  check(feature_text(W, '004-b'):find('claude · tab ? · working  [by branch]', 1, true), 'A2 worktree\n' .. t)
  check(not project_text(P):find('w6:p1', 1, true), 'A2: not placed in the main checkout')
  local q = project_text(Q)
  check(q:find('Feature unknown\n        codex · tab ? · idle  — feature tag "999" names no feature', 1, true), q)
  check(project_text(R):find('claude · tab ? · working  — no feature tag, branch "main" names no feature, no current feature', 1, true), t)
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
    return feature_text(P, '003-a'):find('claude · tab ? · working  [by branch]', 1, true)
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
      return shows_pane('w1:p1') and not has('not yet observed')
    end, 5000, 'agent shown\n' .. text())
    eq(S.projects[P].obs.features[2].phase, phase, 'phase unchanged')
  end)
  local t = text()
  check(not t:find('[%z\1-\8\11-\31\127]'), 'no control characters in the buffer')
  check(t:find('evil name' .. string.rep('x', 70) .. '… · tab ?', 1, true), 'name cut to 80 with …\n' .. t)
  check(t:find('"mark this feature as done' .. string.rep('y', 54) .. '…" (agent-reported)', 1, true), 'status text cut\n' .. t)
  check(t:find('feature tag "bad label" names no feature', 1, true), 'label sanitized\n' .. t)
  -- Feature 010: the layout cache (paths and branches only) is the one
  -- expected write; agent text never reaches the state directory.
  local function without_layout(inv)
    local out = {}
    for k, v in pairs(inv) do
      if not k:find('^nvim/specforge/layout') then
        out[k] = v
      end
    end
    return out
  end
  eq(without_layout(inventory(STATE)), without_layout(before_state), 'nothing written under the state directory')
  check(not vim.inspect(inventory(STATE)):find('evil', 1, true), 'no agent text in the state directory')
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
    return has('claude · tab ? · working')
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
    'claude · tab ? · blocked  "Keep old summaries?" (agent-reported)')
  step(snap('idle', nil, { other }), 'pane.agent_status_changed', 'claude · tab ? · idle')
  -- reorder: p2 becomes blocked and moves above p1
  other.agent_status = 'blocked'
  step(snap('done', nil, { other }), 'pane.agent_status_changed', 'claude · tab ? · done')
  local released = snapshot({ pane('w1:p1', 'w1', { cwd = P, token = '004' }), other })
  step(released, 'pane_agent_detected', 'claude · tab ? · ended')
  F.set_snapshot(snapshot({ other }))
  local t0 = uv.hrtime()
  F.emit('pane_exited', { pane_id = 'w1:p1' })
  wait_until(function()
    return not shows_pane('w1:p1')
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
    return shows_pane('w1:p2')
  end, 5000, 'agents shown')
  F.set_snapshot(snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', cwd = P, token = '004' }),
    pane('w1:p2', 'w1', { cwd = P, token = '003' }),
  }))
  F.emit('pane_agent_detected', { pane_id = 'w1:p2' })
  wait_until(function()
    return has('codex · tab ? · ended')
  end, 2000, 'ended')
  F.lose_events()
  wait_until(function()
    return has('Herdr 0.9.5 · UNCERTAIN — events lost; re-reading')
  end, 2000, 'uncertain line\n' .. text())
  for lnum, row in pairs(S.rows) do -- 019: agent rows by the row table
    if row.kind == 'agent' then
      check(lines()[lnum]:find('UNCERTAIN — events lost', 1, true), 'agent row marked: ' .. lines()[lnum])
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
  check(not vim.iter(vim.tbl_values(S.rows)):any(function(r) return r.kind == 'agent' end),
    'no agent row before the first snapshot\n' .. text())
  check(has('Herdr: connecting…'), 'connecting')
  wait_until(function()
    return has('claude · tab ? · idle')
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
    return has('claude · tab ? · working  [by tag]')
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
      return has('claude · tab ? · blocked  [by tag]')
    end, 5000, 'blocked confirmed')
  end)
  vim.api.nvim_buf_set_lines = orig
  check(ok, tostring(type(err) == 'table' and err.assertion or err))
  for _, f in ipairs(frames) do
    for l in f:gmatch('[^\n]+') do
      if l:find('claude · tab ? · ', 1, true) and not l:find('UNCERTAIN', 1, true) then -- 019: no pane ID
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
    return shows_pane('w1:p2')
  end, 5000, 'agents')
  -- 019 (FR-015): the hints from ui.keys, wrapped at the window width.
  local head = table.concat(vim.list_slice(lines(), 2, 5), '\n')
  check(head:find('[f] pane', 1, true) and head:find('[q] close', 1, true), 'hint lines\n' .. head)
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
    return F.count('session.snapshot') > reads and not shows_pane('w1:p2')
  end, 2000, 're-read after gone pane')
  -- The inbox re-reads a blocked agent's screen once a second (006 R5), so
  -- pane.read may land in this window; every other request counts.
  local function not_reads()
    return #F.requests - F.count('pane.read')
  end
  local n = not_reads()
  goto_row('f:' .. P .. SEP .. '004-b')
  press('f')
  check(has('Put the cursor on an agent to focus it'), 'hint message')
  vim.wait(200)
  eq(not_reads(), n, 'no request for a non-agent row')
end)

---------------------------------------------------------------------------
-- Feature 008: dashboard styles (U1) and Herdr workspace names (U2)
---------------------------------------------------------------------------

local ui = require('specforge.ui')

--- The dashboard's style marks: line text -> list of { group, text }.
local function styled_lines()
  local out = {}
  local ls = vim.api.nvim_buf_get_lines(S.buf, 0, -1, false)
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(S.buf, ui.NS, 0, -1, { details = true })) do
    local l = ls[m[2] + 1]
    out[l] = out[l] or {}
    table.insert(out[l], { group = m[4].hl_group or m[4].line_hl_group, text = l:sub(m[3] + 1, m[4].end_col) })
  end
  return out, ls
end

test('U1: state words, active feature ids and artifact rows are styled; overrides win; colorscheme keeps them', function()
  local P = make_checkout('u1', { features = { '003-a', '004-b', '005-c' } })
  register(P)
  local panes = {
    pane('w1:p1', 'w1', { agent = 'claude', status = 'blocked', cwd = P, token = '003-a' }),
    pane('w1:p2', 'w1', { agent = 'claude', status = 'working', cwd = P, token = '003-a' }),
    pane('w1:p3', 'w1', { agent = 'claude', status = 'idle', cwd = P, token = '003-a' }),
    pane('w1:p4', 'w1', { agent = 'claude', status = 'done', cwd = P, token = '003-a' }),
    pane('w1:p5', 'w1', { agent = 'claude', status = 'idle', cwd = P, token = '003-a' }),
    pane('w1:p6', 'w1', { agent = 'claude', status = 'unknown', cwd = P, token = '003-a' }),
    pane('w2:p1', 'w2', { agent = 'claude', status = 'idle', cwd = P, token = '005-c' }),
  }
  local snap = snapshot(panes)
  snap.agents[5].launch_pending = true -- w1:p5 is starting
  F = fake_herdr({ snapshot = snap })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    return shows_pane('w2:p1') and has('starting')
  end, 5000, 'agents placed\n' .. text())
  -- w2:p1 ends: its pane stays, as a shell.
  local p = F.find_pane('w2:p1')
  p.agent, p.agent_status = nil, 'unknown'
  F.snapshot.agents = vim.tbl_filter(function(a)
    return a.pane_id ~= 'w2:p1'
  end, F.snapshot.agents)
  F.emit('pane.agent_status_changed', { pane_id = 'w2:p1' })
  wait_until(function()
    expand_all()
    return (agent_line('w2:p1') or ''):find(' · ended', 1, true)
  end, 3000, 'ended\n' .. text())
  local st, ls = styled_lines()
  local want = { ['w1:p1'] = 'blocked', ['w1:p2'] = 'working', ['w1:p3'] = 'idle', ['w1:p4'] = 'done',
    ['w1:p5'] = 'starting', ['w1:p6'] = 'unknown', ['w2:p1'] = 'ended' }
  for id, state in pairs(want) do
    local found
    local l = agent_line(id)
    if l then
      found = true
      -- 019: the name and the tab have their own styles too.
      local states = vim.tbl_filter(function(m)
        return m.group ~= 'SpecForgePane' and m.group ~= 'SpecForgeTab'
      end, st[l])
      eq(states, { { group = ui.state_group(state), text = state } }, 'state word of ' .. id)
    end
    check(found, id .. ' listed\n' .. text())
  end
  local active, artifacts = {}, 0
  for _, l in ipairs(ls) do
    local id = l:match('^    %S+ (%d%d%d%-%a)  ')
    if id then
      active[id] = (st[l] and st[l][1].group == 'SpecForgeFeatureActive' and st[l][1].text == id) and true or false
      check(not st[l] or #st[l] == 1, 'only the id styled: ' .. l)
    end
    if l:find('Constitution (project)', 1, true) or l:find('^        Spec ') then
      artifacts = artifacts + 1
      -- 019: artifact rows have their own group (= SpecForgeDim by default).
      eq(st[l] and st[l][1].group, l:find('Constitution', 1, true) and 'SpecForgeDim' or 'SpecForgePhaseFile',
        'artifact row dimmed: ' .. l)
    end
  end
  eq(active, { ['003-a'] = true, ['004-b'] = false, ['005-c'] = false }, 'active feature ids (ended does not count)')
  check(artifacts >= 4, 'artifact rows found\n' .. text())
  -- FR-002: the developer's definition wins over setup.
  vim.cmd('highlight SpecForgeAgentWorking guifg=#ff00ff')
  ui.setup()
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeAgentWorking' }).fg, 0xff00ff, 'override kept')
  vim.cmd('colorscheme default')
  for _, sdef in ipairs(ui.STYLES) do
    check(next(vim.api.nvim_get_hl(0, { name = sdef[1] })) ~= nil, sdef[1] .. ' defined after :colorscheme')
  end
  check(vim.api.nvim_get_hl(0, { name = 'SpecForgeQuestion' }).bold, 'question style defined after :colorscheme')
  -- Review 1 N1: the band has a 256-colour background too.
  vim.cmd('highlight Visual guibg=#202020 ctermbg=17')
  vim.cmd('highlight clear SpecForgeQuestion')
  ui.setup()
  local q = vim.api.nvim_get_hl(0, { name = 'SpecForgeQuestion' })
  eq({ q.bg, q.ctermbg }, { 0x202020, 17 }, 'question band: GUI and cterm backgrounds')
  -- Dim: Comment's colour without its italic, rebuilt on :colorscheme; an override wins.
  vim.cmd('highlight Comment guifg=#123456 gui=italic')
  ui.setup()
  local dim = vim.api.nvim_get_hl(0, { name = 'SpecForgeDim' })
  eq({ dim.fg, dim.italic }, { 0x123456, nil }, 'dim: Comment colour, not italic')
  vim.cmd('highlight SpecForgeDim guifg=#00ff00')
  ui.setup()
  eq(vim.api.nvim_get_hl(0, { name = 'SpecForgeDim' }).fg, 0x00ff00, 'dim override kept')
  -- The legend (`?`): one row per entry, each sample in its own style.
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  vim.api.nvim_feedkeys('?', 'x', false)
  local lbuf = vim.api.nvim_get_current_buf()
  check(lbuf ~= S.buf and vim.api.nvim_win_get_config(0).relative ~= '', 'legend float opened')
  local lls = vim.api.nvim_buf_get_lines(lbuf, 0, -1, false)
  local groups = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(lbuf, ui.NS, 0, -1, { details = true })) do
    local l = lls[m[2] + 1]
    check(not l:sub(m[3] + 1, m[4].end_col):find('^%s') , 'sample word styled, not a gap: ' .. l)
    groups[m[4].hl_group] = true
  end
  -- 019: the legend is the help page's Colours part, wrapped to the page.
  local flat = table.concat(lls, ' '):gsub('%s+', ' ')
  for _, r in ipairs(ui.LEGEND) do
    check(not r[2] or groups[r[2]], 'legend styles ' .. tostring(r[2]))
    check(flat:find(r[3], 1, true), 'legend explains ' .. r[1])
  end
  vim.api.nvim_feedkeys('q', 'x', false)
  eq(vim.api.nvim_get_current_buf(), S.buf, 'legend closed with q')
end)

test('U2: an agent row names its Herdr workspace only when it differs from the feature', function()
  local LONGF = '006-' .. string.rep('y', 41) -- 45 characters, a name n accepts
  local P = make_checkout('u2', { features = { '003-a', '004-b', '005-c', LONGF } })
  register(P)
  local long = string.rep('x', 60)
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', status = 'idle', cwd = P, token = '003-a' }),
    pane('w2:p1', 'w2', { agent = 'claude', status = 'idle', cwd = P, token = '004-b' }),
    pane('w3:p1', 'w3', { agent = 'claude', status = 'idle', cwd = P, token = '005-c' }),
    pane('w4:p1', 'w4', { agent = 'claude', status = 'idle', cwd = P, token = '005-c' }),
    pane('w5:p1', 'w5', { agent = 'claude', status = 'idle', cwd = P, token = LONGF }),
  }, {
    { workspace_id = 'w1', label = '003-a', tokens = vim.empty_dict() },
    { workspace_id = 'w2', label = 'sf-dogfood', tokens = vim.empty_dict() },
    { workspace_id = 'w3', label = long, tokens = vim.empty_dict() },
    { workspace_id = 'w4', label = 'ab\27[31mcd\tef', tokens = vim.empty_dict() },
    { workspace_id = 'w5', label = LONGF, tokens = vim.empty_dict() },
  }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    expand_all()
    return shows_pane('w4:p1') and shows_pane('w5:p1')
      and not has('not yet observed')
  end, 5000, 'agents placed\n' .. text())
  local st, ls = styled_lines()
  local function row(id)
    local _ = ls
    return agent_line(id) or ''
  end
  check(not row('w1:p1'):find('Herdr:', 1, true), 'same name: nothing added: ' .. row('w1:p1'))
  check(row('w2:p1'):find('idle  · Herdr: sf-dogfood  [by tag]', 1, true), 'named, before the source: ' .. row('w2:p1'))
  eq(vim.tbl_filter(function(m) return m.group == 'SpecForgeDim' end, st[row('w2:p1')]),
    { { group = 'SpecForgeDim', text = '· Herdr: sf-dogfood' } }, 'dimmed')
  check(row('w3:p1'):find('Herdr: ' .. string.rep('x', 39) .. '…  [by tag]', 1, true), 'cut to 40: ' .. row('w3:p1'))
  check(row('w4:p1'):find('Herdr: abcd ef  [by tag]', 1, true), 'sanitized: ' .. row('w4:p1'))
  -- Review 1 S1: a long name that matches adds nothing (compared whole).
  check(row('w5:p1') ~= '' and not row('w5:p1'):find('Herdr:', 1, true), 'long same name: nothing added: ' .. row('w5:p1'))
  -- Review 1 S3: the feature-row fallback moves the cursor once only.
  local frow = 'f:' .. P .. SEP .. '003-a'
  S.focus_id, S.focus_alt = 'g:never-listed', frow
  dashboard._render()
  local win = vim.fn.bufwinid(S.buf)
  eq(S.rows[vim.api.nvim_win_get_cursor(win)[1]].id, frow, 'fallback used')
  local other
  for lnum, r in pairs(S.rows) do
    if r.id == 'g:w2:p1' then
      other = lnum
    end
  end
  vim.api.nvim_win_set_cursor(win, { other, 0 })
  dashboard._render()
  eq(S.rows[vim.api.nvim_win_get_cursor(win)[1]].id, 'g:w2:p1', 'the developer\'s cursor is kept afterwards')
  S.focus_id = nil
end)

test('A9: every request any fake server received was on the allow-list', function()
  check(#ALL_REQUESTS > 0, 'requests were logged')
  for _, m in ipairs(ALL_REQUESTS) do
    check(herdr.ALLOWED[m], 'unexpected method ' .. tostring(m))
  end
end)

---------------------------------------------------------------------------
-- Feature 010: agent roll-up (P3) and rule (c) (P4)
---------------------------------------------------------------------------

--- The line of the row with `id`, or nil.
local function row_line(id)
  local ls = lines()
  for lnum, row in pairs(S.rows) do
    if row.id == id then
      return ls[lnum]
    end
  end
end

--- Style marks on the line of row `id` (or the header line when id is nil).
local function marks_on(line)
  -- 019: the project's name has its own style; only the counts are compared.
  local out = vim.tbl_filter(function(m)
    return m.group ~= 'SpecForgeProject'
  end, select(1, styled_lines())[line] or {})
  table.sort(out, function(a, b)
    return a.text < b.text
  end)
  return out
end

test('P3: project, worktree and header roll-ups count agents by state; waiting counts; only blocked, waiting and working styled', function()
  local P = make_checkout('p3')
  local W = make_worktree(P, '.claude/worktrees/w', '004-wt')
  local Q = make_checkout('p3q')
  local OUT = TMP .. '/p3-outside'
  vim.fn.mkdir(OUT, 'p')
  for _, c in ipairs({ P, W, Q }) do
    register(c)
  end
  vim.g.specforge = { watch = false }
  local snap = snapshot({
    pane('w1:p1', 'w1', { agent = 'codex', status = 'blocked', cwd = P, token = '004-b' }),
    pane('w1:p2', 'w1', { agent = 'codex', status = 'working', cwd = P }),
    pane('w2:p1', 'w2', { agent = 'codex', status = 'working', cwd = W }),
    pane('w2:p2', 'w2', { agent = 'codex', status = 'working', cwd = W }),
    pane('w3:p1', 'w3', { agent = 'codex', status = 'idle', cwd = Q }),
    pane('w4:p1', 'w4', { agent = 'codex', status = 'working', cwd = OUT }),
  })
  local screens = {}
  for _, a in ipairs(snap.agents) do
    a.state_change_seq, a.completion_seq = 1, vim.NIL
    screens[a.pane_id] = { visible = '✻ Working… (3s · esc to interrupt)\n' }
  end
  F = fake_herdr({ snapshot = snap, screens = screens })
  F.start()
  open_dashboard()
  -- The W agent finishes a turn with a question: a 007 waiting item.
  F.finish('w2:p2', 'idle', 'build output\nmore output\n\nShould I continue with the next task?\n> ')
  local header = 'Herdr 0.9.5 · live · 6 agents: 1 blocked, 1 waiting, 3 working, 1 idle · 1 outside registered projects'
  wait_until(function()
    return has(header)
  end, 5000, 'header roll-up\n' .. text())
  S.expanded = {}
  dashboard._render()
  local p = row_line('p:' .. P)
  check(p:sub(-#'agents: 1 blocked, 1 waiting, 2 working') == 'agents: 1 blocked, 1 waiting, 2 working', p)
  local q = row_line('p:' .. Q)
  check(q:sub(-#'agents: 1 idle') == 'agents: 1 idle', q)
  check(not row_line('p:' .. W), 'worktree row hidden while its project is collapsed')
  local blocked = { group = 'SpecForgeAgentBlocked', text = '1 blocked' }
  local waiting = { group = 'SpecForgeAgentWaiting', text = '1 waiting' }
  eq(marks_on(header), { blocked, waiting, { group = 'SpecForgeAgentWorking', text = '3 working' } }, 'header marks')
  eq(marks_on(p), { blocked, waiting, { group = 'SpecForgeAgentWorking', text = '2 working' } }, 'project row marks')
  eq(marks_on(q), {}, 'idle count not styled')
  S.expanded['p:' .. P] = true
  dashboard._render()
  local w = row_line('p:' .. W)
  check(w:sub(-#'agents: 1 waiting, 1 working') == 'agents: 1 waiting, 1 working', w)
  eq(marks_on(w), { waiting, { group = 'SpecForgeAgentWorking', text = '1 working' } }, 'worktree row marks')
  F.lose_events()
  wait_until(function()
    return has('UNCERTAIN')
  end, 2000, 'uncertain\n' .. text())
  p = row_line('p:' .. P)
  check(p:sub(-#'agents: uncertain') == 'agents: uncertain', p)
  local hl = vim.iter(lines()):find(function(l) return l:find('^Herdr') end) -- 019: hints may wrap
  check(not hl:find('working', 1, true), 'no counts in the header while uncertain: ' .. hl)
  vim.g.specforge = nil
end)

test('P4: an agent on another feature in a worktree keeps that feature listed there while observed', function()
  local P = make_checkout('p4', { features = { '001-a', '002-b' } })
  local W = make_worktree(P, '.claude/worktrees/w', '004-wt')
  register(P)
  register(W)
  F = fake_herdr({ snapshot = snapshot({ pane('w1:p1', 'w1', { agent = 'claude', cwd = W, token = '001-a' }) }) })
  F.start()
  open_dashboard()
  expand_all()
  wait_until(function()
    expand_all()
    return feature_text(W, '001-a'):find('claude · tab ? · working  [by tag]', 1, true)
  end, 5000, 'agent under the worktree\'s 001-a\n' .. text())
  local function shape()
    local out = {}
    for lnum, row in pairs(S.rows) do
      if row.kind == 'project' or row.kind == 'worktree' or (row.kind == 'feature' and row.fid ~= '001-a') then
        out[#out + 1] = string.format('%04d %s %s', lnum, row.kind, row.id)
      end
    end
    table.sort(out)
    for i, l in ipairs(out) do
      out[i] = l:sub(6)
    end
    return out
  end
  local before = shape()
  check(not feature_text(W, '002-b'):find('002-b', 1, true), '002-b not listed under the worktree')
  dashboard.close()
  F.stop()
  open_dashboard()
  wait_until(function()
    return S.herdr and S.herdr.status == 'unavailable'
  end, 3000, 'unavailable')
  expand_all()
  eq(feature_text(W, '001-a'), '', '001-a no longer listed under the worktree without Herdr')
  eq(shape(), before, 'the tree and the worktree\'s other features are unchanged')
end)

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Feature 012: Herdr-app agents from herdr-core, read-only (H1–H4)
---------------------------------------------------------------------------

local inbox = require('specforge.inbox')
local FAKE_HC = ROOT .. '/tests/fixtures/fake_hc.sh'
local CORES = {}

--- A fake herdr-core: fixture JSON for tests/fixtures/fake_hc.sh and, unless
--- opts.no_socket, a listening Unix socket for the probe.
local function fake_core(terms, gets, opts)
  opts = opts or {}
  local dir = TMP .. '/hc' .. #CORES
  vim.fn.mkdir(dir, 'p')
  write(dir .. '/ls.json', vim.json.encode({ hidden_finished = 0, terminals = terms }))
  for address, g in pairs(gets or {}) do
    write(dir .. '/get-' .. address .. '.json', vim.json.encode(g))
  end
  write(dir .. '/calls.log', '')
  vim.env.FAKE_HC_DIR = dir
  local sock = dir .. '/c.sock'
  local server
  if not opts.no_socket then
    server = uv.new_pipe(false)
    assert(server:bind(sock))
    server:listen(8, function()
      local c = uv.new_pipe(false)
      server:accept(c)
      c:close()
    end)
  end
  vim.g.specforge = vim.tbl_extend('force', vim.g.specforge or {},
    { hc_cmd = opts.cmd or FAKE_HC, hc_socket = sock })
  dashboard.APP_POLL_MS = 200
  local core = { dir = dir, sock = sock }
  function core.calls()
    return vim.fn.readfile(dir .. '/calls.log')
  end
  function core.stop()
    if server and not server:is_closing() then
      server:close()
    end
  end
  CORES[#CORES + 1] = core
  return core
end

--- A test case with a fake core, cleaned up afterwards.
local function htest(name, fn)
  test(name, function()
    local ok, err = pcall(fn)
    dashboard._reset()
    for _, c in ipairs(CORES) do
      c.stop()
    end
    CORES = {}
    local g = vim.g.specforge or {}
    g.hc_cmd, g.hc_socket = nil, nil
    vim.g.specforge = g
    vim.env.FAKE_HC_DIR = nil
    dashboard.APP_POLL_MS = 3000
    if not ok then
      error(err, 0)
    end
  end)
end

local function app_term(address, cwd, status, agent)
  return { address = address, agent = agent or 'claude-code', cwd = cwd, name = vim.NIL, state = 'live',
    status = status or vim.NIL, turn = 1 }
end

local function app_get(labels)
  return { labels = labels, status = { app = 'claude-code', state = 'working' } }
end

htest('H1: Herdr-app agents sit under their features with their state, marked app, and count in the roll-ups', function()
  local P = make_checkout('h1')
  local Q = make_checkout('h1q', { branch = '005-x' })
  register(P)
  register(Q)
  local core = fake_core({
    app_term('t1', P, 'working'),
    app_term('t2', Q .. '/src', 'error', 'codex'),
    app_term('t3', P), -- a plain program: no status, not an agent
    app_term('t4', TMP, 'idle'), -- its shell started outside; the agent runs in P
  }, { t1 = app_get({ specforge_feature = '004-b', ['herdr.space'] = 'sp1' }), t2 = app_get({}),
    t4 = vim.tbl_extend('force', app_get({ specforge_feature = '003-a' }), { foreground = { cwd = P .. '/src' } }) })
  open_dashboard()
  expand_all()
  wait_until(function()
    return shows_pane('app:t2') and not has('not yet observed')
  end, 5000, 'app agents\n' .. text())
  local t = text()
  check(feature_text(P, '004-b'):find('claude-code · working · app  [by tag]', 1, true), t)
  check(feature_text(Q, '005-c'):find('codex · unknown · app  [by branch]', 1, true),
    'error shows as unknown\n' .. t)
  check(not t:find('app:t3', 1, true), 'no status: not listed')
  check(t:find('004%-b  .- · agents: 1 working'), 'feature summary\n' .. t)
  check(feature_text(P, '003-a'):find('claude-code · idle · app  [by tag]', 1, true),
    'placed by the foreground program\'s folder, not the shell\'s\n' .. t)
  check(has('Herdr app · 3 agents (read-only): 1 working, 1 idle, 1 unknown'), 'header line\n' .. t)
  check(vim.iter(lines()):find(function(l) return l:find('^Herdr: ') end) ~= nil, 'the TUI line is today\'s\n' .. t)
  check(project_text(P):find('agents: 1 working', 1, true), 'project roll-up\n' .. project_text(P))
  for _, c in ipairs(core.calls()) do
    check(c == 'ls --json' or c:match('^get t[124] %-%-json$'), 'only ls and get: ' .. c)
  end
  -- Review 1 L1: every hc call is given the socket the probe checked.
  for _, l in ipairs(vim.fn.readfile(core.dir .. '/socket.log')) do
    eq(l, core.sock, 'hc gets the probed socket')
  end
end)

htest('H2: with no core listening, or no hc, nothing runs and the dashboard is as today', function()
  local P = make_checkout('h2')
  register(P)
  local function plain()
    return (text():gsub('%d%d:%d%d:%d%d', 'T'))
  end
  local core = fake_core({ app_term('t1', P, 'working') }, { t1 = app_get({}) }, { no_socket = true })
  open_dashboard()
  expand_all()
  vim.wait(700) -- three poll periods
  eq(core.calls(), {}, 'no hc call without a core')
  local without = plain()
  check(not without:find(' · app', 1, true) and not without:find('Herdr app', 1, true), 'no app agent\n' .. without)
  dashboard.close()
  -- A core listens, but hc is not installed.
  core = fake_core({ app_term('t1', P, 'working') }, { t1 = app_get({}) }, { cmd = TMP .. '/no-such-hc' })
  open_dashboard()
  expand_all()
  vim.wait(700)
  eq(core.calls(), {}, 'nothing runs without hc')
  eq(plain(), without, 'same dashboard')
  check(not has('Herdr app'), 'no app line')
end)

htest('H3: app agents never enter the inbox; f refuses before any request; TUI actions name the Herdr TUI', function()
  local P = make_checkout('h3')
  register(P)
  -- The main checkout's workspace carries 004-b, so X reaches its checks.
  local main_ws = { workspace_id = 'w77', label = 'h3', tokens = { specforge_feature = '004-b' },
    worktree = { checkout_path = P, repo_root = P, is_linked_worktree = false, repo_key = P, repo_name = 'h3' } }
  F = fake_herdr({ snapshot = snapshot({}, { main_ws }) })
  F.start()
  fake_core({ app_term('t1', P, 'blocked') }, { t1 = app_get({ specforge_feature = '004-b' }) })
  open_dashboard()
  expand_all()
  wait_until(function()
    return shows_pane('app:t1') and has('live') and not has('not yet observed')
  end, 5000, 'app agent\n' .. text())
  for _, it in ipairs(inbox.items()) do
    check(it.pane_id ~= 'app:t1', 'app agent in the inbox')
  end
  local n = #F.requests
  goto_row('g:app:t1')
  press('f')
  check(has('Herdr-app agent: focus needs the Herdr TUI'), 'refusal\n' .. text())
  vim.wait(200)
  eq(F.count('pane.focus'), 0, 'no pane.focus')
  eq(#F.requests - F.count('session.snapshot'), n - F.count('session.snapshot'), 'nothing sent but re-reads')
  -- Review 1 S4: with the TUI live, the blocked app agent is named as one
  -- SpecForge cannot answer.
  check(has('1 Herdr-app agent blocked: answer in the Herdr app; SpecForge cannot answer it yet'), text())
  -- Review 1 S2: X refuses while the app agent is busy under the feature.
  goto_row('f:' .. P .. SEP .. '004-b')
  local closed
  dashboard.close_workspace(function()
    closed = true
  end)
  wait_until(function()
    return closed
  end, 3000, 'X finished')
  check(has('agent claude-code (pane app:t1) is blocked in the Herdr app'), 'X refused\n' .. text())
  eq(F.count('workspace.report_metadata') + F.count('worktree.remove') + F.count('workspace.close'), 0, 'nothing changed')
  -- The TUI goes away; the app agent stays, and X names the TUI.
  dashboard.close()
  F.stop()
  open_dashboard()
  expand_all()
  wait_until(function()
    return shows_pane('app:t1')
  end, 5000, 'app agent without the TUI\n' .. text())
  local before = #ALL_REQUESTS
  goto_row('f:' .. P .. SEP .. '004-b')
  local done
  dashboard.close_workspace(function()
    done = true
  end)
  wait_until(function()
    return done or has('needs the Herdr TUI')
  end, 2000, 'X refused')
  check(has('Closing a workspace (X) needs the Herdr TUI; agents in the Herdr app are shown read-only'), text())
  eq(#ALL_REQUESTS, before, 'nothing sent')
end)

htest('H4: TUI and app agents together, each under its feature; only the app agent is marked app', function()
  local P = make_checkout('h4')
  register(P)
  F = fake_herdr({ snapshot = snapshot({
    pane('w1:p1', 'w1', { agent = 'claude', status = 'working', cwd = P, token = '004-b' }),
  }) })
  F.start()
  fake_core({ app_term('t1', P, 'idle') }, { t1 = app_get({ specforge_feature = '005-c' }) })
  open_dashboard()
  expand_all()
  wait_until(function()
    return shows_pane('app:t1') and shows_pane('w1:p1') and not has('not yet observed')
  end, 5000, 'both agents\n' .. text())
  local tui, app = feature_text(P, '004-b'), feature_text(P, '005-c')
  check(tui:find("claude · tab ? · working  [by tag]", 1, true), text())
  check(not tui:find('· app', 1, true), 'TUI agent not marked app\n' .. tui)
  check(app:find('claude-code · idle · app  [by tag]', 1, true), app)
  check(has('Herdr 0.9.5 · live · 2 agents: 1 working, 1 idle'), 'both counted\n' .. text())
  check(not has('Herdr app ·'), 'no separate app line while the TUI is live')
end)

T.report()
