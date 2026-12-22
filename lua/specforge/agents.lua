-- Herdr agent views and their placement under features (Feature 004).
-- Mostly pure: turning a snapshot into agent views, the FR-002 placement
-- rule, ended tracking, sanitizing and sorting. The only I/O is
-- read_context (git branch and .specify/feature.json), run only for
-- registered checkouts that contain an agent. Agent text is data: it is
-- sanitized before display and never logged.
local uv = vim.uv
local observer = require('specforge.observer')

local M = {}

M.TOKEN = 'specforge_feature'
M.MAX_TEXT = 80
M.STATES = { 'blocked', 'working', 'idle', 'done', 'starting', 'unknown', 'ended' }
local KNOWN = { idle = true, working = true, blocked = true, done = true, unknown = true }
local RANK = {}
for i, s in ipairs(M.STATES) do
  RANK[s] = i
end

---------------------------------------------------------------------------
-- Sanitizing (R10)
---------------------------------------------------------------------------

--- Make untrusted text safe to show on one line: no control characters or
--- escape sequences, whitespace collapsed, at most 80 characters (or max).
--- Feature 008: Herdr workspace names on agent rows are cut to this length.
M.WORKSPACE_LABEL_MAX = 40

function M.sanitize(s, max)
  local limit = max or M.MAX_TEXT
  if type(s) ~= 'string' then
    return ''
  end
  s = s:gsub('\27%[[0-?]*[ -/]*[@-~]', '') -- CSI
    :gsub('\27%][^\7\27]*\7', '') -- OSC ended by BEL
    :gsub('\27%][^\7\27]*\27\\', '') -- OSC ended by ST
    :gsub('\27.?', '') -- any other escape
    :gsub('\194[\128-\159]', '') -- C1 controls (UTF-8)
    :gsub('[\t\n\r\11\12]', ' ')
    :gsub('[%z\1-\31\127]', '')
    :gsub('%s+', ' ')
  s = vim.trim(s)
  local chars = {}
  for ch in s:gmatch('[%z\1-\127\192-\253][\128-\191]*') do
    chars[#chars + 1] = ch
    if #chars > limit then
      break
    end
  end
  if #chars > limit then
    return table.concat(chars, '', 1, limit - 1) .. '…'
  end
  return table.concat(chars)
end

---------------------------------------------------------------------------
-- Placement (FR-002, R8)
---------------------------------------------------------------------------

--- The registered checkout with the longest path containing `place`.
function M.checkout_for(place, checkouts)
  if type(place) ~= 'string' then
    return nil
  end
  local best
  for _, c in ipairs(checkouts) do
    if observer.contains(c, place) and (not best or #c > #best) then
      best = c
    end
  end
  return best
end

local function by_prefix(features, nnn)
  local hit
  for _, id in ipairs(features) do
    if id:sub(1, 4) == nnn .. '-' then
      if hit then
        return nil -- ambiguous
      end
      hit = id
    end
  end
  return hit
end

--- Apply the FR-002 rule. ctx = { features = {ids}, pane_token,
--- workspace_token, branch, current }. Returns {feature, source} or
--- {reason}.
function M.place(ctx)
  local features = ctx.features or {}
  local label = ctx.pane_token
  if label == nil or label == '' then
    label = ctx.workspace_token
  end
  if type(label) == 'string' and label ~= '' then
    for _, id in ipairs(features) do
      if id == label then
        return { feature = id, source = 'label' }
      end
    end
    local hit = label:match('^%d%d%d$') and by_prefix(features, label)
    if hit then
      return { feature = hit, source = 'label' }
    end
    return { reason = 'feature tag "' .. M.sanitize(label) .. '" names no feature' }
  end
  local b = ctx.branch
  if type(b) == 'string' then
    local nnn = b:match('^(%d%d%d)$') or b:match('^(%d%d%d)%-')
    local hit = nnn and by_prefix(features, nnn)
    if hit then
      return { feature = hit, source = 'branch' }
    end
  end
  local cur = type(ctx.current) == 'string' and ctx.current:match('^specs/([^/]+)/?$')
  if cur then
    for _, id in ipairs(features) do
      if id == cur then
        return { feature = id, source = 'current' }
      end
    end
  end
  local bpart = type(b) == 'string' and ('branch "' .. M.sanitize(b) .. '" names no feature') or 'detached HEAD'
  return { reason = 'no feature tag, ' .. bpart .. ', no current feature' }
end

---------------------------------------------------------------------------
-- Views (R5)
---------------------------------------------------------------------------

local function token_of(t)
  local v = type(t) == 'table' and t[M.TOKEN] or nil
  return type(v) == 'string' and v or nil
end

--- One view per agent pane in the snapshot, skipping own_pane_id. Panes in
--- `seen` that remain but are no longer agents become `ended`. Returns
--- views and the updated seen (pane_id -> last view).
function M.views(snapshot, own_pane_id, seen)
  seen = seen or {}
  local is_agent, pending, seqs, completions = {}, {}, {}, {}
  for _, a in ipairs(snapshot.agents or {}) do
    if type(a) == 'table' and type(a.pane_id) == 'string' then
      is_agent[a.pane_id] = true
      -- Feature 005 (R3): an agent Herdr is still launching shows as starting.
      pending[a.pane_id] = a.launch_pending == true
      -- Feature 006 (R3): part of the blocked episode's identity.
      seqs[a.pane_id] = type(a.state_change_seq) == 'number' and a.state_change_seq or 0
      -- Feature 007 (R2): the finished turn's marker, an integer or nil.
      completions[a.pane_id] = type(a.completion_seq) == 'number' and a.completion_seq or nil
    end
  end
  local views, new_seen = {}, {}
  for _, p in ipairs(snapshot.panes or {}) do
    local id = p.pane_id
    if id ~= own_pane_id then
      if is_agent[id] or (type(p.agent) == 'string' and p.agent ~= '') then
        local state = KNOWN[p.agent_status] and p.agent_status or 'unknown'
        if pending[id] and (state == 'unknown' or state == 'idle') then
          state = 'starting'
        end
        local labels = type(p.state_labels) == 'table' and p.state_labels or {}
        local text = labels[state] ~= nil and M.sanitize(labels[state]) or nil
        local name = M.sanitize(p.display_agent)
        if name == '' then
          name = M.sanitize(p.agent)
        end
        local v = {
          pane_id = id,
          workspace_id = p.workspace_id,
          tab_id = type(p.tab_id) == 'string' and p.tab_id or nil, -- Feature 019 (R3)
          name = name ~= '' and name or 'agent',
          state = state,
          status_text = text ~= '' and text or nil,
          place = (type(p.foreground_cwd) == 'string' and p.foreground_cwd)
            or (type(p.cwd) == 'string' and p.cwd) or nil,
          pane_token = token_of(p.tokens),
          -- Feature 006: the blocked episode's identity (data model).
          terminal_id = type(p.terminal_id) == 'string' and p.terminal_id or nil,
          kind = M.sanitize(p.agent),
          session = type(p.agent_session) == 'table' and type(p.agent_session.value) == 'string'
            and p.agent_session.value or nil,
          seq = seqs[id] or 0,
          completion = completions[id], -- Feature 007
          blocked_label = labels.blocked ~= nil and M.sanitize(labels.blocked) or nil,
          -- Feature 012: where the agent runs, the Herdr TUI or the Herdr
          -- app (herdr-core). `source` is already the placement source.
          origin = p.origin == 'app' and 'app' or 'tui',
        }
        if v.blocked_label == '' then
          v.blocked_label = nil
        end
        views[#views + 1] = v
        new_seen[id] = v
      elseif seen[id] then
        local v = vim.deepcopy(seen[id])
        v.state, v.status_text = 'ended', nil
        v.pane_token = token_of(p.tokens) or v.pane_token
        v.terminal_id, v.kind, v.session, v.seq, v.blocked_label, v.completion = nil, nil, nil, nil, nil, nil
        views[#views + 1] = v
        new_seen[id] = v
      end
    end
  end
  return views, new_seen
end

--- Feature 012 (research R7): an agent that runs in the Herdr app is
--- shown read-only: never in the inbox, never acted on.
function M.is_app(v)
  return type(v) == 'table' and v.origin == 'app'
end

--- Sort by state (blocked, working, idle, done, unknown, ended), then pane ID.
function M.sort(views)
  table.sort(views, function(a, b)
    local ra, rb = RANK[a.state] or 99, RANK[b.state] or 99
    if ra ~= rb then
      return ra < rb
    end
    return a.pane_id < b.pane_id
  end)
  return views
end

---------------------------------------------------------------------------
-- Checkout context (R7) and building the placement
---------------------------------------------------------------------------

M._read_log = {} -- checkouts whose branch and feature.json were read (tests)

local function read_feature_json(checkout, cb)
  observer._spawn(function()
    local real = observer._resolve_within(checkout, observer.join(checkout, '.specify/feature.json'))
    if not real then
      return nil
    end
    local st = uv.fs_stat(real)
    if not st or st.type ~= 'file' or st.size > 65536 then
      return nil
    end
    local fd = uv.fs_open(real, bit.bor(uv.constants.O_RDONLY, uv.constants.O_NONBLOCK or 0), 0)
    if not fd then
      return nil
    end
    local fst = uv.fs_fstat(fd)
    local data = fst and fst.type == 'file' and uv.fs_read(fd, 65536, 0) or nil
    uv.fs_close(fd)
    local ok, obj = pcall(vim.json.decode, data or '')
    if ok and type(obj) == 'table' and type(obj.feature_directory) == 'string' then
      -- Spec Kit may store the folder relative (specs/<id>, ./specs/<id>) or
      -- absolute inside the checkout; reduce both to specs/<id>.
      local dir = obj.feature_directory:gsub('^%./', '')
      if dir:sub(1, #checkout + 1) == checkout .. '/' then
        dir = dir:sub(#checkout + 2)
      end
      return dir
    end
    return nil
  end, function(current)
    cb(type(current) == 'string' and current or nil)
  end)
end

--- Read the branch and current Spec Kit feature of one checkout.
--- cb({branch, current}) runs on the main loop.
function M.read_context(checkout, cb)
  M._read_log[#M._read_log + 1] = checkout
  local ctx, pending = {}, 2
  local function step()
    pending = pending - 1
    if pending == 0 then
      vim.schedule(function()
        cb(ctx)
      end)
    end
  end
  local ok = pcall(vim.system, { 'git', '-c', 'core.fsmonitor=false', '-C', checkout, 'symbolic-ref', '--short', '-q', 'HEAD' },
    { text = true, timeout = 2000 }, function(res)
      if res.code == 0 then
        local b = vim.trim(res.stdout or '')
        ctx.branch = b ~= '' and b or nil
      end
      step()
    end)
  if not ok then
    step()
  end
  read_feature_json(checkout, function(current)
    ctx.current = current
    step()
  end)
end

local function canonical(path)
  if type(path) ~= 'string' or path:sub(1, 1) ~= '/' then
    return nil
  end
  return uv.fs_realpath(path) or vim.fs.normalize(path)
end

--- Build the placement of every agent in `snapshot`.
--- checkouts: ordered canonical paths; observations: path -> Feature 001
--- observation (or nil). cb({by_feature, unknown, outside, outside_views,
--- total, seen}); outside_views are the views outside every checkout
--- (Feature 006 lists their blocked agents too).
function M.build(snapshot, checkouts, observations, own_pane_id, seen, cb)
  local views, new_seen = M.views(snapshot, own_pane_id, seen)
  local ws_token, ws_label = {}, {}
  for _, w in ipairs(snapshot.workspaces or {}) do
    if type(w) == 'table' and w.workspace_id then
      ws_token[w.workspace_id] = token_of(w.tokens)
      -- Feature 008 (R7): the name Herdr's sidebar shows for the workspace.
      -- Kept whole, so it compares with the feature; cut only for display
      -- (Review 1 S1).
      local label = M.sanitize(w.label)
      ws_label[w.workspace_id] = label ~= '' and label or nil
    end
  end
  -- Feature 019 (research R3): the tab an agent runs in, as Herdr's top
  -- bar shows it: its number, and its label when renamed.
  local tabs = {}
  for _, t in ipairs(type(snapshot.tabs) == 'table' and snapshot.tabs or {}) do
    if type(t) == 'table' and type(t.tab_id) == 'string' then
      tabs[t.tab_id] = t
    end
  end
  for _, v in ipairs(views) do
    v.workspace_label = ws_label[v.workspace_id]
    local t = v.tab_id and tabs[v.tab_id]
    if t then
      v.tab_number = type(t.number) == 'number' and t.number or nil
      local label = M.sanitize(t.label, 40)
      v.tab_label = (label ~= '' and label ~= tostring(t.number)) and label or nil
      v.tab_panes = type(t.pane_count) == 'number' and t.pane_count or nil
    end
  end
  local result = { by_feature = {}, unknown = {}, outside = 0, outside_views = {}, total = #views, seen = new_seen }
  local groups, order = {}, {}
  for _, v in ipairs(views) do
    local c = M.checkout_for(canonical(v.place), checkouts)
    if c then
      if not groups[c] then
        groups[c] = {}
        order[#order + 1] = c
      end
      table.insert(groups[c], v)
    else
      result.outside = result.outside + 1
      result.outside_views[#result.outside_views + 1] = v
    end
  end
  local pending = #order + 1
  local function step()
    pending = pending - 1
    if pending == 0 then
      for _, t in pairs(result.by_feature) do
        for _, list in pairs(t) do
          M.sort(list)
        end
      end
      for _, list in pairs(result.unknown) do
        M.sort(list)
      end
      cb(result)
    end
  end
  for _, c in ipairs(order) do
    local obs = observations[c]
    if not obs then
      result.unknown[c] = groups[c]
      for _, v in ipairs(groups[c]) do
        v.reason = 'checkout not yet observed'
      end
      step()
    else
      local ids = {}
      for _, f in ipairs(obs.features or {}) do
        ids[#ids + 1] = f.id
      end
      M.read_context(c, function(ctx)
        for _, v in ipairs(groups[c]) do
          local pl = M.place({
            features = ids, pane_token = v.pane_token, workspace_token = ws_token[v.workspace_id],
            branch = ctx.branch, current = ctx.current,
          })
          v.feature, v.source, v.reason = pl.feature, pl.source, pl.reason
          if pl.feature then
            result.by_feature[c] = result.by_feature[c] or {}
            local list = result.by_feature[c][pl.feature] or {}
            result.by_feature[c][pl.feature] = list
            list[#list + 1] = v
          else
            result.unknown[c] = result.unknown[c] or {}
            table.insert(result.unknown[c], v)
          end
        end
        step()
      end)
    end
  end
  vim.schedule(step)
end

return M
