-- Read-only scratch dashboard: rendering, keyboard actions and refresh
-- lifecycle. Observations live in memory for the editor session. While it
-- is open it also observes Herdr (Feature 004): a Herdr status line, agent
-- rows under each feature, a "Feature unknown" group, and the f key that
-- focuses an agent's pane. Agent state lives only while the buffer exists.
-- Feature 005 adds feature workspaces: a Workspace row under each feature
-- and the keys n (new feature), w (open in workspace), A (start agent) and
-- X (close workspace). Git is read (through specforge.workspaces) only
-- while Herdr is live, so without Herdr nothing runs a process (001 FR-008).
-- Feature 006 adds the Human Inbox: an "Inbox (N)" section at the top while
-- agents are blocked, and the keys i (inbox view) and L (audit trail). Both
-- views open in a split below the dashboard and close with it.
-- Feature 007 lists waiting agents (?) in the same section, with the
-- judge's marks and its "Judge replied" lines, and hands the Herdr
-- connection to specforge.watch while the dashboard is closed; R opens the
-- reply rules view (specforge.rules).
local observer = require('specforge.observer')
local registry = require('specforge.registry')
local reader = require('specforge.reader')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local workspaces = require('specforge.workspaces')
local inbox = require('specforge.inbox')
local audit = require('specforge.audit')
local ui = require('specforge.ui')

local M = {}

-- Two lines, so a normal window shows every key (dogfooding 006 F1).
local HINTS = {
  '[j/k] move  [Enter] expand/open  [n] new feature  [w] workspace  [A] agent  [X] close ws  [f] focus agent',
  '[i] inbox  [L] audit  [R] rules  [a] add  [d] discover  [r] refresh  [x] remove  [v] vocabulary  [?] colours  [q] close',
}
local MAX_MESSAGES = 40

-- How an agent was placed (Feature 004 FR-002), as the agent row says it.
local SOURCE_TEXT = { label = 'by tag', branch = 'by branch', current = 'by current feature' }

local S = {
  buf = nil,
  session = 0, -- bumped on open and close; late callbacks compare it
  members = {}, -- canonical path -> true
  order = {}, -- sorted member paths
  registry_errors = {},
  projects = {}, -- path -> { obs, error, refreshing, token }
  expanded = {}, -- row id -> true
  item_errors = {}, -- row id -> message (open failures)
  messages = {},
  rows = {}, -- line number -> row
  refreshes = 0, -- completed refresh requests (diagnostics/tests)
  herdr = nil, -- last herdr on_change state
  agents = nil, -- last agents.build result
  seen = {}, -- pane_id -> last agent view (ended tracking)
  build_token = 0,
  stale = true, -- agent rows not yet rebuilt from a snapshot confirmed while live
  repos = {}, -- checkout path -> workspaces.read_repo result (read while Herdr is live)
  focus_id = nil, -- row to put the cursor on at the next render that shows it
  agent_warned = {}, -- invalid agent configurations already reported
  pending = nil, -- lines of the confirmation now open, shown at the top
  acting = false, -- a confirmed action is running
}
M._state = S

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function fmt_time(t)
  return t and os.date('%Y-%m-%d %H:%M:%S', t) or 'never'
end

local function name_of(path)
  return vim.fs.basename(path)
end

-- The Messages section at the bottom keeps the history; each message is also
-- shown as a notification, because the bottom of a long dashboard is often
-- off-screen (008 dogfooding).
local function message(text, level)
  table.insert(S.messages, 1, os.date('%H:%M:%S ') .. text)
  while #S.messages > MAX_MESSAGES do
    table.remove(S.messages)
  end
  pcall(vim.notify, text, level or vim.log.levels.INFO, { title = 'SpecForge' })
end
M._message = message

local function project(path)
  local p = S.projects[path]
  if not p then
    p = { token = 0 }
    S.projects[path] = p
  end
  return p
end

local function set_members(entries)
  S.members, S.order = {}, {}
  for _, e in ipairs(entries) do
    S.members[e.path] = true
    S.order[#S.order + 1] = e.path
  end
end

local function add_member(path)
  if not S.members[path] then
    S.members[path] = true
    S.order[#S.order + 1] = path
    table.sort(S.order)
  end
end

local function drop_member(path)
  S.members[path] = nil
  for i, p in ipairs(S.order) do
    if p == path then
      table.remove(S.order, i)
      break
    end
  end
  S.projects[path] = nil
  for id in pairs(S.expanded) do
    local rest = id:sub(3)
    if rest == path or rest:sub(1, #path + 1) == path .. '\0' then
      S.expanded[id] = nil
    end
  end
end

local function is_open()
  return S.buf ~= nil and vim.api.nvim_buf_is_valid(S.buf)
end
M.is_open = is_open

local function expand_input(input)
  local p = vim.trim(input)
  if p == '~' or p:sub(1, 2) == '~/' then
    p = (vim.uv.os_homedir() or '') .. p:sub(2)
  end
  if p:sub(1, 1) ~= '/' then
    p = observer.join(vim.uv.cwd(), p)
  end
  return p
end
M._expand_input = expand_input

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

local function state_text(art)
  local s = art.state
  local text = ({
    present = 'present',
    available = 'available',
    missing = 'missing',
    empty = 'empty (incomplete)',
    unreadable = 'unreadable',
    unsafe = 'unsafe — not opened',
  })[s] or tostring(s)
  if art.reason and s ~= 'present' and s ~= 'available' then
    text = text .. ' (' .. art.reason .. ')'
  end
  return text
end

local function project_status(p)
  if p.refreshing and not p.obs and not p.error then
    return 'refreshing…'
  end
  local parts = {}
  if p.obs then
    parts[#parts + 1] = 'observed ' .. fmt_time(p.obs.time)
  end
  if p.error then
    parts[#parts + 1] = (p.obs and 'OUTDATED — ' or 'UNAVAILABLE — ') .. p.error
  end
  if p.refreshing then
    parts[#parts + 1] = 'refreshing…'
  end
  return table.concat(parts, ' · ')
end

local function herdr_line()
  local h = S.herdr
  if not h or h.status == 'connecting' then
    return 'Herdr: connecting…'
  end
  local v = agents.sanitize(h.version or '?')
  if h.status == 'live' then
    local a = S.agents
    local line = string.format('Herdr %s · live · %d agent%s', v, a and a.total or 0, (a and a.total == 1) and '' or 's')
    if a and a.outside > 0 then
      line = line .. string.format(' · %d outside registered projects', a.outside)
    end
    return line
  elseif h.status == 'uncertain' then
    return string.format('Herdr %s · UNCERTAIN — %s', v, agents.sanitize(h.reason))
  end
  return string.format('Herdr: %s — %s', h.status, agents.sanitize(h.reason))
end

--- Agents placed under one feature, or nil when Herdr is not observed.
local function feature_agents(path, fid)
  local a = S.agents
  local t = a and a.by_feature[path]
  return t and t[fid] or {}
end

--- True while agent rows may show state Herdr has not confirmed: the
--- connection was not live, or is live again but the views are still
--- built from a snapshot read before that (FR-005).
local function rows_uncertain()
  local h = S.herdr
  return h and (h.status == 'uncertain' or (h.status == 'live' and S.stale))
end

local function uncertain_reason()
  if S.herdr.status == 'uncertain' then
    return agents.sanitize(S.herdr.reason)
  end
  return 're-reading after reconnecting'
end

local function agent_summary(path, fid)
  local h = S.herdr
  if not h or h.status == 'connecting' then
    return 'connecting…'
  elseif h.status == 'unavailable' then
    return 'Herdr unavailable'
  elseif h.status == 'incompatible' then
    return 'Herdr incompatible'
  elseif rows_uncertain() then
    return 'uncertain'
  end
  local list = feature_agents(path, fid)
  if #list == 0 then
    return 'none'
  end
  local counts = {}
  for _, v in ipairs(list) do
    counts[v.state] = (counts[v.state] or 0) + 1
  end
  local parts = {}
  for _, st in ipairs(agents.STATES) do
    if counts[st] then
      parts[#parts + 1] = counts[st] .. ' ' .. st
    end
  end
  return table.concat(parts, ', ')
end

--- An agent row's text, and its style marks relative to the text's start
--- (008): the state word, and the dimmed "· Herdr: <label>" suffix when the
--- agent's Herdr workspace is named differently from its feature (FR-016).
local function agent_text(v, tail)
  local text = string.format('Agent %s (pane %s)  ', agents.sanitize(v.name), agents.sanitize(v.pane_id))
  local marks = { { #text, #text + #v.state, ui.state_group(v.state) } }
  text = text .. v.state
  if v.status_text then
    text = text .. '  "' .. agents.sanitize(v.status_text) .. '" (agent-reported)'
  end
  if rows_uncertain() then
    text = text .. '  UNCERTAIN — ' .. uncertain_reason()
  end
  if v.workspace_label and v.workspace_label ~= v.feature then
    local suffix = '  · Herdr: ' .. agents.sanitize(v.workspace_label, agents.WORKSPACE_LABEL_MAX)
    marks[#marks + 1] = { #text + 2, #text + #suffix, ui.DIM }
    text = text .. suffix
  end
  return text .. tail, marks
end

local function agent_row(v)
  return { kind = 'agent', id = 'g:' .. v.pane_id, pane_id = v.pane_id }
end

local function herdr_observed()
  local h = S.herdr
  return h and (h.status == 'live' or h.status == 'uncertain')
end

local workspace_text -- forward (defined below, used by build)

local function herdr_live()
  return S.herdr ~= nil and S.herdr.status == 'live'
end

--- The feature's workspace status, or nil when it cannot be computed.
local function feature_status(path, fid)
  local repo = S.repos[path]
  if not herdr_live() or not repo or repo.error or not S.herdr.snapshot then
    return nil
  end
  return workspaces.status(repo, fid, S.herdr.snapshot, S.order)
end

--- The Workspace row of a feature (contracts/dashboard.md, Lines).
workspace_text = function(path, fid)
  if not herdr_live() then
    return 'Workspace: not observed (' .. herdr_line() .. ')'
  end
  local repo = S.repos[path]
  if repo and repo.error then
    return 'Workspace: ' .. agents.sanitize(repo.error)
  end
  local st = feature_status(path, fid)
  if not st then
    return 'Workspace: reading Git…'
  end
  local text
  if st.summary == 'none' then
    text = 'Workspace — none (press w to open one)'
  else
    local parts = {}
    if st.workspace then
      local label = agents.sanitize(st.workspace.label)
      parts[#parts + 1] = agents.sanitize(st.workspace.workspace_id) .. (label ~= '' and (' "' .. label .. '"') or '')
    end
    if st.worktree then
      parts[#parts + 1] = agents.sanitize(workspaces.home_short(st.worktree))
    end
    if st.main then
      parts[#parts + 1] = 'main checkout'
    end
    if st.summary == 'complete' then
      parts[#parts + 1] = 'complete'
    else
      parts[#parts + 1] = 'missing: ' .. workspaces.part_text(st.missing) .. ' (press w)'
    end
    text = 'Workspace ' .. table.concat(parts, ' · ')
  end
  if st.mismatch then
    text = text .. ' · ⚠ Spec Kit current feature is ' .. agents.sanitize(st.mismatch) .. ', not specs/' .. fid
  end
  if st.label_mismatch then
    text = text .. ' · ⚠ feature tag "' .. agents.sanitize(st.label_mismatch) .. '" does not match branch ' .. fid
  end
  return text
end

local function build()
  local lines, rows, marks = {}, {}, {}
  -- Feature 008: a line may carry style marks { col_start, col_end, group }
  -- (0-based bytes), placed only from this layout (FR-010).
  local function add(text, row, lmarks)
    lines[#lines + 1] = text
    if row then
      rows[#lines] = row
    end
    for _, m in ipairs(lmarks or {}) do
      if m[3] then
        marks[#marks + 1] = { line = #lines - 1, col_start = m[1], col_end = math.min(m[2], #text), group = m[3] }
      end
    end
  end
  local function shift(lmarks, by)
    for _, m in ipairs(lmarks) do
      m[1], m[2] = m[1] + by, m[2] + by
    end
    return lmarks
  end
  add('SpecForge — Spec Kit projects (read-only)')
  for _, h in ipairs(HINTS) do
    add(h)
  end
  add(herdr_line())
  add('')
  if S.pending then
    for _, l in ipairs(S.pending) do
      add(l)
    end
    add('')
  end
  -- Feature 006: the inbox section, only while Herdr is live.
  -- Feature 007: blocked (!) and waiting (?) items together, then the
  -- continue policy's automatic replies of the last 10 minutes.
  local waiting = herdr_live() and inbox.items() or {}
  local policy = package.loaded['specforge.policy']
  local replied = herdr_live() and policy and policy.recent_replies() or {}
  local win = S.buf and vim.fn.bufwinid(S.buf) or -1
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  local function fit(l)
    if vim.fn.strdisplaywidth(l) > width then
      return vim.fn.strcharpart(l, 0, math.max(1, width - 1)) .. '…'
    end
    return l
  end
  if #waiting > 0 or #replied > 0 then
    add(string.format('Inbox (%d)', #waiting))
    for _, it in ipairs(waiting) do
      local text, qcol, qend = inbox.line_for(it)
      local lmarks = { { 2, 2 + #inbox.mark(it), inbox.mark_group(it) } }
      if qcol then
        lmarks[2] = { 2 + qcol, 2 + qend, ui.QUESTION }
      end
      add(fit('  ' .. text), { kind = 'inbox', id = 'i:' .. it.pane_id, pane_id = it.pane_id }, lmarks)
    end
    for i, r in ipairs(replied) do
      if i > 3 then
        break
      end
      local secs = math.floor((vim.uv.now() - r.time) / 1000)
      local age = secs < 60 and (secs .. 's') or (math.floor(secs / 60) .. 'm')
      add(fit(string.format('  Judge replied to %s (%s) with %s %s ago', r.agent or 'agent', agents.sanitize(r.feature),
        agents.sanitize(r.rule or '?'), age)))
    end
    add('')
  end
  if #S.order == 0 then
    add('No projects registered. Press a to add a checkout, or d to discover projects under a folder you approve.')
  end
  for _, path in ipairs(S.order) do
    local p = project(path)
    local pid = 'p:' .. path
    local open = S.expanded[pid]
    add(string.format('%s %s  %s  %s', open and '▾' or '▸', name_of(path), path, project_status(p)),
      { kind = 'project', id = pid, path = path })
    if open then
      local obs = p.obs
      if not obs then
        add('    ' .. (p.error and ('No observation available: ' .. p.error) or 'Not observed yet.'))
      else
        local c = obs.constitution
        local cid = 'c:' .. path
        local ctext = string.format('    Constitution (project)  %s  %s%s', c.rel, state_text(c),
          S.item_errors[cid] and ('  ERROR: ' .. S.item_errors[cid]) or '')
        add(ctext, { kind = 'artifact', id = cid, path = path, art = c }, { { 4, #ctext, ui.DIM } })
        if obs.features_error then
          add('    Features: ' .. (obs.features_retained and 'OUTDATED — ' or 'unavailable — ') .. obs.features_error)
        end
        if #obs.features == 0 and not obs.features_error then
          add('    No features: no feature folders under specs/.')
        end
        for _, f in ipairs(obs.features) do
          local fid = 'f:' .. path .. '\0' .. f.id
          local fopen = S.expanded[fid]
          local head = string.format('    %s %s  ', fopen and '▾' or '▸', f.id)
          local status
          if f.reserved then
            status = f.phase
          elseif f.ok then
            status = string.format('%s — %s · observed %s', f.phase,
              f.phase_known and 'evidence complete' or f.reason, fmt_time(f.time))
            if #f.missing > 0 then
              status = status .. ' · missing: ' .. table.concat(f.missing, ', ')
            end
          else
            status = 'UNAVAILABLE — ' .. f.error
          end
          if f.outdated then
            status = status .. ' · OUTDATED — ' .. f.outdated
          end
          local fmarks = {}
          if not rows_uncertain() then
            for _, v in ipairs(feature_agents(path, f.id)) do
              if v.state ~= 'ended' then
                local col = #head - #f.id - 2
                fmarks[1] = { col, col + #f.id, ui.FEATURE_ACTIVE }
                break
              end
            end
          end
          add(head .. status .. ' · agents: ' .. agent_summary(path, f.id),
            { kind = 'feature', id = fid, path = path, fid = f.id }, fmarks)
          if fopen then
            if #f.artifacts == 0 and not f.reserved then
              add('        No artifacts could be listed.')
            end
            for _, art in ipairs(f.artifacts) do
              local aid = 'a:' .. path .. '\0' .. art.rel
              local atext = string.format('        %-28s %s%s', art.label .. (art.phase and ' (' .. art.rel:match('[^/]+$') .. ')' or ''),
                state_text(art), S.item_errors[aid] and ('  ERROR: ' .. S.item_errors[aid]) or '')
              add(atext, { kind = 'artifact', id = aid, path = path, art = art }, { { 8, #atext, ui.DIM } })
            end
            add('        ' .. workspace_text(path, f.id),
              { kind = 'workspace', id = 'w:' .. path .. '\0' .. f.id, path = path, fid = f.id })
            if not herdr_observed() then
              add('        Agents: not observed (' .. herdr_line() .. ')')
            else
              local list = feature_agents(path, f.id)
              if #list == 0 then
                add('        No agent is working on this feature.')
              end
              for _, v in ipairs(list) do
                local text, amarks = agent_text(v, '  [' .. (SOURCE_TEXT[v.source] or v.source) .. ']')
                add('        ' .. text, agent_row(v), shift(amarks, 8))
              end
            end
          end
        end
      end
      local unknown = herdr_observed() and S.agents and S.agents.unknown[path]
      if unknown and #unknown > 0 then
        add('    Feature unknown')
        for _, v in ipairs(unknown) do
          local text, amarks = agent_text(v, '  — ' .. agents.sanitize(v.reason))
          add('        ' .. text, agent_row(v), shift(amarks, 8))
        end
      end
    end
  end
  if #S.registry_errors > 0 then
    add('')
    add('Registry problems:')
    for _, e in ipairs(S.registry_errors) do
      add('  ' .. e.file .. ': ' .. e.error)
    end
  end
  if #S.messages > 0 then
    add('')
    add('Messages:')
    for _, m in ipairs(S.messages) do
      add('  ' .. m)
    end
  end
  return lines, rows, marks
end

local function current_row()
  if not is_open() then
    return nil
  end
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return nil
  end
  return S.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

local function render()
  if not is_open() then
    return
  end
  local keep = current_row()
  local lines, rows, marks = build()
  vim.bo[S.buf].modifiable = true
  vim.api.nvim_buf_set_lines(S.buf, 0, -1, false, lines)
  ui.apply(S.buf, marks)
  vim.bo[S.buf].modifiable = false
  vim.bo[S.buf].modified = false
  S.rows = rows
  local win = vim.fn.bufwinid(S.buf)
  if win ~= -1 then
    local target
    for lnum, row in pairs(rows) do
      if keep and row.id == keep.id then
        target = lnum
      end
    end
    if S.focus_id then
      for lnum, row in pairs(rows) do
        if row.id == S.focus_id then
          target = lnum
          S.focus_id, S.focus_alt = nil, nil
        end
      end
    end
    -- Feature 008: a second choice while the first row is not listed yet.
    -- Used once: later renders keep the developer's cursor, and only the
    -- agent row itself can still move it (Review 1 S3).
    if S.focus_id and S.focus_alt then
      for lnum, row in pairs(rows) do
        if row.id == S.focus_alt then
          target = lnum
          S.focus_alt = nil
        end
      end
    end
    if not target then
      local first
      for lnum in pairs(rows) do
        if not first or lnum < first then
          first = lnum
        end
      end
      local cur = math.min(vim.api.nvim_win_get_cursor(win)[1], #lines)
      for lnum = cur, 1, -1 do
        if rows[lnum] then
          target = lnum
          break
        end
      end
      target = target or first or cur
    end
    vim.api.nvim_win_set_cursor(win, { target, 0 })
  end
end
M._render = render

---------------------------------------------------------------------------
-- Herdr observation (Feature 004)
---------------------------------------------------------------------------

--- Place the agents of the last confirmed snapshot. No Herdr request.
local function rebuild_agents()
  local h = S.herdr
  if not is_open() or not h or not h.snapshot then
    return
  end
  S.build_token = S.build_token + 1
  local token, session = S.build_token, S.session
  local observations = {}
  for _, path in ipairs(S.order) do
    observations[path] = S.projects[path] and S.projects[path].obs or nil
  end
  agents.build(h.snapshot, vim.list_slice(S.order), observations, vim.env.HERDR_PANE_ID, S.seen, function(result)
    if S.session ~= session or S.build_token ~= token or not is_open() then
      return
    end
    S.agents, S.seen = result, result.seen
    if S.herdr and S.herdr.status == 'live' and S.herdr.snapshot == h.snapshot then
      S.stale = false
    end
    M._feed_inbox(result)
    render()
  end)
end
M._rebuild_agents = rebuild_agents

--- Pass every placed agent view to the inbox (Feature 006): the project
--- is the checkout, the feature as placed by FR-002 of Feature 004.
function M._feed_inbox(result)
  local views, placement = {}, {}
  -- Feature 007: the main checkout, so a worktree's agents use the
  -- project's continue policy.
  local function main_of(path)
    local repo = S.repos[path]
    return type(repo) == 'table' and repo.main_checkout or nil
  end
  for path, t in pairs(result.by_feature) do
    for fid, list in pairs(t) do
      for _, v in ipairs(list) do
        views[#views + 1] = v
        placement[v.pane_id] = { project = path, feature = fid, main = main_of(path) }
      end
    end
  end
  for path, list in pairs(result.unknown) do
    for _, v in ipairs(list) do
      views[#views + 1] = v
      placement[v.pane_id] = { project = path, main = main_of(path) }
    end
  end
  for _, v in ipairs(result.outside_views or {}) do
    views[#views + 1] = v
  end
  inbox.update(views, placement)
end

local function on_herdr_change(session)
  return function(state)
    if S.session ~= session or not is_open() then
      return
    end
    local was_live = S.herdr and S.herdr.status == 'live'
    S.herdr = state
    if state.status ~= 'live' then
      S.stale = true
    elseif not was_live then
      M._read_repos()
    end
    if state.snapshot then
      rebuild_agents()
    else
      S.agents = nil
    end
    render()
  end
end

local function stop_herdr()
  inbox.stop()
  herdr.stop()
  S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
  S.build_token = S.build_token + 1
end

---------------------------------------------------------------------------
-- Refresh lifecycle (T015)
---------------------------------------------------------------------------

--- Merge a successful read with the prior observation, keeping successful
--- prior data for scopes that failed this time (marked outdated).
local function merge(prior, result)
  local prior_features = {}
  if prior then
    for _, f in ipairs(prior.features) do
      if f.ok then
        prior_features[f.id] = f
      end
    end
  end
  if result.features_error and prior then
    for _, f in ipairs(prior.features) do
      local copy = vim.deepcopy(f)
      copy.outdated = result.features_error
      result.features[#result.features + 1] = copy
    end
    result.features_retained = #prior.features > 0
  else
    for i, f in ipairs(result.features) do
      if not f.ok and prior_features[f.id] then
        local copy = vim.deepcopy(prior_features[f.id])
        copy.outdated = f.error
        result.features[i] = copy
      end
    end
  end
  return result
end

--- Show the checkout's reserved feature (Feature 005, FR-004) from the
--- branch its last Git read found. Replaces an earlier reserved row.
local function apply_reserved(path)
  local p = S.projects[path]
  local repo = S.repos[path]
  if not p or not p.obs then
    return
  end
  local kept = {}
  for _, f in ipairs(p.obs.features) do
    if not f.reserved then
      kept[#kept + 1] = f
    end
  end
  p.obs.features = kept
  if repo and not repo.error then
    for _, w in ipairs(repo.worktrees or {}) do
      if w.path == path then
        observer.with_reserved(p.obs, w.branch)
      end
    end
  end
end

--- Read Git for one checkout (only while Herdr is live). on_done() after.
local function read_repo(path, on_done)
  if not herdr_live() then
    return on_done()
  end
  local session = S.session
  workspaces.read_repo(path, function(repo)
    if S.session == session and S.members[path] then
      S.repos[path] = repo
      apply_reserved(path)
    end
    on_done()
  end, vim.list_slice(S.order))
end

--- Read Git for every checkout, then redraw and re-place agents.
function M._read_repos(on_done)
  local paths = vim.list_slice(S.order)
  local pending = #paths + 1
  local session = S.session
  local function step()
    pending = pending - 1
    if pending == 0 then
      if S.session == session and is_open() then
        render()
        rebuild_agents()
      end
      if on_done then
        on_done()
      end
    end
  end
  for _, path in ipairs(paths) do
    read_repo(path, step)
  end
  step()
end

local function refresh_one(path, on_done)
  local p = project(path)
  p.token = p.token + 1
  p.refreshing = true
  local token, session = p.token, S.session
  observer.read_project(path, function(result)
    vim.schedule(function()
      local function finish()
        local live = S.session == session and S.members[path] and S.projects[path] == p and p.token == token
        if live then
          p.refreshing = false
          if result.ok then
            p.obs = merge(p.obs, result)
            p.error = nil
            apply_reserved(path)
          else
            p.error = result.error
          end
          render()
          rebuild_agents()
        end
        S.refreshes = S.refreshes + 1
        if on_done then
          on_done(live)
        end
      end
      if S.session == session and S.members[path] and herdr_live() then
        read_repo(path, finish)
      else
        finish()
      end
    end)
  end)
end

--- Refresh every registered checkout. Discovery is never part of refresh.
function M.refresh(on_done)
  local pending = #S.order
  if pending == 0 then
    render()
    if on_done then
      on_done()
    end
    return
  end
  for _, path in ipairs(vim.list_slice(S.order)) do
    refresh_one(path, function()
      pending = pending - 1
      if pending == 0 and on_done then
        on_done()
      end
    end)
  end
  render()
end

local function reload_membership()
  local entries, errors = registry.list()
  set_members(entries)
  S.registry_errors = errors
  for path in pairs(S.projects) do
    if not S.members[path] then
      S.projects[path] = nil
    end
  end
end

---------------------------------------------------------------------------
-- Source opening (T012)
---------------------------------------------------------------------------

local function target_window(keep)
  local dash = S.buf and vim.fn.bufwinid(S.buf) or -1
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if win ~= dash and win ~= keep and vim.api.nvim_win_get_config(win).relative == '' and not vim.w[win].specforge_aux then
      return win
    end
  end
  return nil
end

--- Show a literal path read-only without autocommands, modelines or swap.
--- An already loaded buffer with unsaved edits is shown untouched; an
--- unmodified one is brought up to date with the file first.
--- opts: project (canonical) and rel attach the reader to a feature's spec
--- or plan, but only in this read-only view (never over a buffer open for
--- editing); line moves the cursor; from_win is a window to keep (for
--- opening from another view).
function M._show_readonly(path, opts)
  opts = opts or {}
  -- Save and restore *global* values only. vim.o would read the current
  -- (dashboard) buffer's local modeline and write it back as the global.
  local G = { scope = 'global' }
  local saved = {}
  for _, opt in ipairs({ 'eventignore', 'modeline', 'modelines' }) do
    saved[opt] = vim.api.nvim_get_option_value(opt, G)
  end
  vim.api.nvim_set_option_value('eventignore', 'all', G)
  vim.api.nvim_set_option_value('modeline', false, G)
  vim.api.nvim_set_option_value('modelines', 0, G)
  local ok, res = pcall(function()
    local buf = vim.fn.bufadd(path) -- literal name, never parsed as Ex
    if not vim.api.nvim_buf_is_loaded(buf) then
      vim.bo[buf].swapfile = false
      vim.bo[buf].modeline = false
      vim.fn.bufload(buf)
      vim.bo[buf].readonly = true
      vim.bo[buf].modifiable = false
    else
      reader.sync_buffer(buf, path)
    end
    vim.bo[buf].buflisted = true
    local keep = opts.from_win
    local win = target_window(keep)
    if win then
      vim.api.nvim_win_set_buf(win, buf)
    else
      local anchor = keep or (S.buf and vim.fn.bufwinid(S.buf)) or -1
      if anchor == -1 then
        anchor = vim.api.nvim_get_current_win()
      end
      win = vim.api.nvim_open_win(buf, false, { split = 'right', win = anchor })
    end
    vim.api.nvim_set_current_win(win)
    local reader_skipped
    if opts.project and reader.supported(opts.rel) then
      if vim.bo[buf].modifiable then
        reader_skipped = true
        message('Reader keys not added: ' .. path .. ' is open for editing in another buffer.')
      else
        reader.attach(buf, opts.project, opts.rel)
      end
    end
    if opts.line then
      local last = vim.api.nvim_buf_line_count(buf)
      vim.api.nvim_win_set_cursor(win, { math.max(1, math.min(opts.line, last)), 0 })
    end
    return { buf = buf, win = win, reader_skipped = reader_skipped }
  end)
  for opt, val in pairs(saved) do
    vim.api.nvim_set_option_value(opt, val, G)
  end
  if not ok then
    return nil, tostring(res)
  end
  return res
end

local function open_artifact(row, on_done)
  local art = row.art
  if art.state == 'missing' then
    S.item_errors[row.id] = 'cannot open: file is missing'
    render()
    if on_done then
      on_done(false)
    end
    return
  end
  local session = S.session
  observer.validate_source(row.path, art.rel, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      local shown, err
      if res.ok then
        shown, err = M._show_readonly(res.path, { project = row.path, rel = art.rel })
      else
        err = res.error
      end
      if shown then
        S.item_errors[row.id] = nil
      else
        S.item_errors[row.id] = err
        message('Open failed: ' .. err)
      end
      render()
      if on_done then
        on_done(shown ~= nil, shown, err)
      end
    end)
  end)
end

--- Revalidate and open project/rel read-only, keeping `from_win`. Used by
--- the vocabulary list. on_done(shown | nil, err, path).
function M.open_source(project, rel, opts, on_done)
  opts = opts or {}
  observer.validate_source(project, rel, function(res)
    vim.schedule(function()
      if not res.ok then
        on_done(nil, res.error)
        return
      end
      local line
      if opts.locate then
        local lok, lines = pcall(vim.fn.readfile, res.path)
        if not lok then
          on_done(nil, 'Cannot read ' .. res.path .. ': ' .. tostring(lines))
          return
        end
        local why
        line, why = opts.locate(lines)
        if not line then
          on_done(nil, why)
          return
        end
      end
      local shown, err = M._show_readonly(res.path, { project = project, rel = rel, line = line, from_win = opts.from_win })
      if shown and opts.locate and vim.bo[shown.buf].modified then
        -- A buffer with unsaved edits differs from the file: place the
        -- cursor by the text actually shown when it is still there.
        local bline = opts.locate(vim.api.nvim_buf_get_lines(shown.buf, 0, -1, false))
        if bline then
          vim.api.nvim_win_set_cursor(shown.win, { bline, 0 })
        end
      end
      on_done(shown, err, res.path)
    end)
  end)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

function M.activate(on_done)
  local row = current_row()
  if not row then
    return
  end
  if row.kind == 'project' or row.kind == 'feature' then
    S.expanded[row.id] = not S.expanded[row.id] or nil
    render()
    if on_done then
      on_done()
    end
  elseif row.kind == 'artifact' then
    open_artifact(row, on_done)
  elseif row.kind == 'inbox' then
    M.open_inbox(row.pane_id)
    if on_done then
      on_done()
    end
  end
end

--- The dashboard's window, or nil when it is not shown.
local function dashboard_win()
  local win = S.buf and vim.fn.bufwinid(S.buf) or -1
  return win ~= -1 and win or nil
end

--- i (or <CR> on an inbox line): open the inbox view below the dashboard.
function M.open_inbox(pane_id)
  if not is_open() then
    return
  end
  return inbox.open_view(pane_id, dashboard_win())
end

--- L: the audit trail, filtered to the project or feature under the cursor.
function M.open_audit()
  local row = current_row()
  local filter = {}
  if row and row.kind == 'project' then
    filter = { project = row.path }
  elseif row and (row.kind == 'feature' or row.kind == 'workspace') and row.fid then
    filter = { project = row.path, feature = row.fid }
  end
  return audit.open_view(filter, dashboard_win())
end

--- Register one validated checkout and populate its row.
function M.register(input, on_done)
  local path = expand_input(input)
  local session = S.session
  observer.check_project(path, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      if not res.ok then
        message('Register failed: ' .. res.error)
        render()
        if on_done then
          on_done(false, res.error)
        end
        return
      end
      local ok, err = registry.add(res.path)
      if not ok then
        message('Register failed for ' .. res.path .. ': ' .. err)
        render()
        if on_done then
          on_done(false, err)
        end
        return
      end
      local was = S.members[res.path]
      add_member(res.path)
      message((was and 'Already registered: ' or 'Registered: ') .. res.path)
      refresh_one(res.path, function()
        if on_done then
          on_done(true, res.path)
        end
      end)
      render()
    end)
  end)
end

--- Discover and register projects under an already approved canonical root.
function M.discover_approved(root, on_done)
  local session = S.session
  message('Discovering under ' .. root .. ' …')
  render()
  observer.discover(root, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      local new, failed = {}, 0
      for _, path in ipairs(res.projects) do
        if not S.members[path] then
          local ok, err = registry.add(path)
          if ok then
            add_member(path)
            new[#new + 1] = path
          else
            failed = failed + 1
            message('Register failed for ' .. path .. ': ' .. err)
          end
        end
      end
      for _, e in ipairs(res.errors) do
        message('Discovery error at ' .. e.path .. ': ' .. e.error)
      end
      if #res.skipped > 0 then
        local outside = 0
        for _, e in ipairs(res.skipped) do
          if e.kind == 'escape' then
            outside = outside + 1
          end
        end
        message(string.format('Discovery skipped %d link(s): %d outside the approved folder, %d broken',
          #res.skipped, outside, #res.skipped - outside))
      end
      message(string.format('Discovery of %s: %d project(s), %d new, %d folder(s) traversed, %d error(s), %.0f ms',
        root, #res.projects, #new, res.dirs, #res.errors + failed, res.elapsed_ms))
      local pending = #new
      for _, path in ipairs(new) do
        refresh_one(path, function()
          pending = pending - 1
          if pending == 0 and on_done then
            on_done(res)
          end
        end)
      end
      render()
      if pending == 0 and on_done then
        on_done(res)
      end
    end)
  end)
end

function M.prompt_register()
  vim.ui.input({ prompt = 'Register checkout: ', completion = 'dir' }, function(input)
    if not input or vim.trim(input) == '' then
      message('Registration cancelled.')
      render()
      return
    end
    M.register(input)
  end)
end

function M.prompt_discover()
  vim.ui.input({ prompt = 'Discover projects under: ', completion = 'dir' }, function(input)
    if not input or vim.trim(input) == '' then
      message('Discovery cancelled.')
      render()
      return
    end
    local session = S.session
    observer.resolve_root(expand_input(input), function(res)
      vim.schedule(function()
        if S.session ~= session then
          return
        end
        if not res.ok then
          message('Discovery failed: ' .. res.error)
          render()
          return
        end
        vim.ui.select({ 'Discover here', 'Cancel' }, {
          prompt = 'Approve discovery root ' .. res.path .. ' ?',
        }, function(choice)
          if choice ~= 'Discover here' then
            message('Discovery cancelled.')
            render()
            return
          end
          M.discover_approved(res.path)
        end)
      end)
    end)
  end)
end

function M.remove_selected()
  local row = current_row()
  if not row or not row.path then
    message('Select a project to remove.')
    render()
    return
  end
  local path = row.path
  -- x sits next to X (close a feature workspace), and on a feature row it
  -- acts on the project, so it asks first.
  vim.ui.select({ 'Remove', 'Cancel' }, {
    prompt = 'Remove project ' .. name_of(path) .. ' from SpecForge (files untouched)?',
  }, function(choice)
    if choice ~= 'Remove' then
      message('Kept ' .. path .. ' in the registry.')
      render()
      return
    end
    local ok, err = registry.remove(path)
    if not ok then
      message('Remove failed for ' .. path .. ': ' .. err)
      render()
      return
    end
    drop_member(path)
    message('Removed from registry (files untouched): ' .. path)
    render()
  end)
end

--- Focus an agent's pane in Herdr (FR-010). Also used by the inbox view's f.
function M.focus_pane(pane_id, on_done)
  local session = S.session
  herdr.focus(pane_id, function(err, _, kind)
    if S.session ~= session then
      return
    end
    if err and kind == 'transport' then
      message('Cannot focus agent pane ' .. agents.sanitize(pane_id) .. ': ' .. agents.sanitize(err))
      render()
    elseif err then
      message('Agent pane ' .. agents.sanitize(pane_id) .. ' is gone')
      herdr.resync()
      render()
    end
    if on_done then
      on_done(err == nil)
    end
  end)
end

--- Focus the agent pane under the cursor in Herdr (FR-010).
function M.focus_selected(on_done)
  local row = current_row()
  if not row or (row.kind ~= 'agent' and row.kind ~= 'inbox') then
    message('Put the cursor on an agent to focus it')
    render()
    if on_done then
      on_done(false)
    end
    return
  end
  M.focus_pane(row.pane_id, on_done)
end

---------------------------------------------------------------------------
-- Feature workspaces (Feature 005; contracts/dashboard.md)
---------------------------------------------------------------------------

local function done_with(on_done, ...)
  if on_done then
    on_done(...)
  end
end

local function say(text, level)
  message(text, level)
  render()
end

--- Prompt pickers (LazyVim's among them) show only one line of the prompt
--- and cut it from the left. So the prompt is one short line that ends
--- with what matters, and the full details are shown at the top of the
--- dashboard while it is open (FR-001).
local function with_details(lines, ask)
  -- Herdr and Git text in the details is made one-line and safe, keeping
  -- the column alignment (Review 1 N7).
  local safe = {}
  for i, l in ipairs(lines) do
    l = tostring(l):gsub('\27%[[0-?]*[ -/]*[@-~]', ''):gsub('\27.?', ''):gsub('[\n\r\t]', ' ')
      :gsub('[%z\1-\31\127]', '')
    safe[i] = vim.fn.strchars(l) > 300 and (vim.fn.strcharpart(l, 0, 299) .. '…') or l
  end
  -- The details are at the top of the buffer: show them even when the
  -- dashboard was scrolled down, then put the cursor back (Review 1 B3).
  -- The view is saved before the details are rendered, so it matches the
  -- buffer after they are removed again (Review 2 R1).
  local win = vim.fn.bufwinid(S.buf or -1)
  local view = win ~= -1 and vim.api.nvim_win_call(win, vim.fn.winsaveview) or nil
  S.pending = safe
  render()
  if view then
    vim.api.nvim_win_call(win, function()
      -- The cursor must move too, or Neovim scrolls back to it.
      vim.fn.winrestview({ topline = 1, lnum = 1, col = 0 })
    end)
  end
  ask(function()
    S.pending = nil
    render()
    if view and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == S.buf then
      vim.api.nvim_win_call(win, function()
        vim.fn.winrestview(view)
      end)
    end
  end)
end

local function confirm_select(lines, prompt, items, k)
  with_details(lines, function(clear)
    vim.ui.select(items, { prompt = prompt }, function(choice)
      clear()
      k(choice)
    end)
  end)
end

local function confirm_input(lines, prompt, k)
  with_details(lines, function(clear)
    vim.ui.input({ prompt = prompt }, function(text)
      clear()
      k(text)
    end)
  end)
end

--- Run a confirmed action; others are refused until it reports back.
local function acting(call, k)
  S.acting = vim.uv.now()
  call(function(out)
    S.acting = false
    k(out)
  end)
end

--- The checkout and feature of the row under the cursor (feature or
--- Workspace row), or nil.
local function feature_row()
  local row = current_row()
  if row and (row.kind == 'feature' or row.kind == 'workspace') and row.fid then
    return row
  end
  return nil
end

--- True when the actions may run; otherwise says why (FR-013).
local function gate(path)
  -- An action reports back within its timeouts; one older than two
  -- minutes is taken as lost, so the keys never stay blocked.
  if S.acting and vim.uv.now() - S.acting < 120000 then
    say('Another action is still running; wait for its message.')
    return false
  end
  if inbox.sending() then
    say('An inbox answer is being sent; wait for it.')
    return false
  end
  if not herdr_live() then
    say('Feature workspaces need Herdr: ' .. herdr_line())
    return false
  end
  local repo = path and S.repos[path]
  if repo and repo.error then
    say(repo.error == 'Not a Git repository' and 'Not a Git repository' or agents.sanitize(repo.error))
    return false
  end
  return true
end

--- After an action: report, re-read membership, observations, Git and the
--- snapshot, and put the cursor on `focus_id` when given.
local function after_action(out, focus_id, text, on_done)
  local failed = out and (out.error or out.result == 'refused' or out.result == 'failed' or out.result == 'partial')
  say(text or workspaces.describe(out), failed and vim.log.levels.WARN or nil)
  if focus_id then
    S.focus_id = focus_id
  end
  local session = S.session
  reload_membership()
  herdr.resync()
  M.refresh(function()
    if S.session == session then
      render()
    end
    done_with(on_done, out)
  end)
end

local function project_name(repo, path)
  return vim.fs.basename(repo and repo.main_checkout or path)
end

--- Ask for a short name; cleaned text is shown again for confirmation.
--- k(short | nil, why).
local function ask_short(k, prompt, default)
  vim.ui.input({ prompt = prompt or 'Short name: ', default = default }, function(input)
    if input == nil or vim.trim(input) == '' then
      return k(nil, 'cancelled')
    end
    local cleaned = workspaces.clean_name(input)
    if not cleaned then
      return k(nil, 'rejected')
    end
    if cleaned == input then
      return k(cleaned)
    end
    ask_short(k, 'Short name (cleaned; Enter to accept): ', cleaned)
  end)
end

local open_feature -- defined after M.open_workspace; used by n and w

local function confirm_start(path, prep, on_done)
  local repo = prep.repo
  local base = agents.sanitize(prep.base or '?')
  local lines = {
    string.format('Start feature %s in %s?', prep.name, project_name(repo, path)),
    string.format('  Branch    %s (new, from %s)', prep.name, base),
    '  Worktree  ' .. prep.folder,
    '  Workspace one new Herdr workspace, feature tag ' .. prep.name,
  }
  local items = { 'Start' }
  if prep.agent then
    lines[#lines + 1] = '  Agent     ' .. prep.agent.kind
    items[#items + 1] = 'Start with agent'
  end
  items[#items + 1] = 'Change base…'
  items[#items + 1] = 'Cancel'
  local prompt = string.format('Start %s from %s?', prep.name, base)
  confirm_select(lines, prompt, items, function(choice)
    if choice == nil or choice == 'Cancel' then
      local out = workspaces.refuse('start', repo.main_checkout, prep.name, 'cancelled at the confirmation', 'cancelled')
      say('New feature cancelled; nothing was created.')
      return done_with(on_done, out)
    end
    if choice == 'Change base…' then
      return vim.ui.input({ prompt = 'Base branch: ', default = prep.base }, function(b)
        if b and repo.branch_set[vim.trim(b)] then
          prep.base = vim.trim(b)
        elseif b then
          say('No local branch named ' .. agents.sanitize(b) .. '; base unchanged.')
        end
        confirm_start(path, prep, on_done)
      end)
    end
    local agent = choice == 'Start with agent' and prep.agent or nil
    say(agent and ('Starting ' .. prep.name .. '; the agent starts when the new shell is ready…')
      or ('Starting ' .. prep.name .. '…'))
    acting(function(k)
      workspaces.start(path, { name = prep.name, folder = prep.folder, base = prep.base, agent = agent }, k)
    end, function(out)
      local st = out.status
      local ready = st and st.worktree and st.workspace
      -- Feature 008 (F3): the start line was typed into the new agent, or
      -- is copied with the reason.
      local sl = out.start_line
      local typed = sl and sl.state == 'typed'
      local next_step = sl and sl.line or ('/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/' .. prep.name .. ' ')
      local copied = ''
      if ready and not typed then
        -- The workspace is usable even when a later step (the agent)
        -- failed, so the next step is copied either way (finding 4).
        vim.fn.setreg('"', next_step)
        copied = '. Next step copied' .. (sl and sl.reason and (' (' .. agents.sanitize(sl.reason) .. ')') or '')
          .. ': ' .. next_step .. '<describe the feature>'
      end
      if out.result == 'ok' then
        local focus = prep.folder
        local fid = 'f:' .. focus .. '\0' .. prep.name
        S.expanded['p:' .. focus] = true
        if typed then
          -- The cursor goes to the agent row, else the feature row (R6).
          S.expanded[fid] = true
          S.focus_alt = fid
          return after_action(out, 'g:' .. sl.pane_id, 'Started ' .. prep.name
            .. '. The next step is waiting in the agent\'s input: press f on the agent to open it.', on_done)
        end
        return after_action(out, fid, 'Started ' .. prep.name .. copied, on_done)
      end
      local focus = st and st.registered and st.worktree
      if focus then
        S.expanded['p:' .. focus] = true
      end
      after_action(out, focus and ('f:' .. focus .. '\0' .. prep.name) or nil, workspaces.describe(out) .. copied,
        on_done)
    end)
  end)
end

--- n: start a new feature in the project under the cursor (FR-001).
function M.new_feature(on_done)
  local row = current_row()
  if not row or not row.path or (row.kind ~= 'project' and row.kind ~= 'feature' and row.kind ~= 'workspace') then
    say('Put the cursor on a project or a feature to start a new feature')
    return done_with(on_done)
  end
  if not gate(row.path) then
    return done_with(on_done)
  end
  local path = row.path
  ask_short(function(short, why)
    if not short then
      local out = workspaces.refuse('start', path, nil, why == 'rejected' and 'name has no usable characters'
        or 'cancelled at the name prompt', why == 'rejected' and 'refused' or 'cancelled')
      say(why == 'rejected' and 'Name rejected: use letters, digits and hyphens.' or 'New feature cancelled; nothing was created.')
      return done_with(on_done, out)
    end
    workspaces.prepare_start(path, short, function(prep)
      if prep.error then
        local out = workspaces.refuse('start', path, nil, prep.error)
        say('Cannot start a feature: ' .. agents.sanitize(prep.error))
        return done_with(on_done, out)
      end
      if prep.agent_error and not S.agent_warned[prep.agent_error] then
        S.agent_warned[prep.agent_error] = true
        message('Agent configuration ignored: ' .. prep.agent_error)
      end
      if prep.existing then
        -- Review 1 B1/L4: finish the feature that already has this short
        -- name (for example after an interrupted start) instead of
        -- silently starting the next number.
        local ex = prep.existing
        local lines = {
          string.format('A feature named %s already exists in %s.', ex, project_name(prep.repo, path)),
          string.format('  Open %s: finish what is missing (worktree, workspace, feature tag) or focus it.', ex),
          string.format('  Start %s: a new, separate feature from %s.', prep.name, prep.base or '?'),
        }
        local open_item, new_item = 'Open ' .. ex, 'Start ' .. prep.name .. ' as a new feature'
        return confirm_select(lines, string.format('%s exists. Open it?', ex),
          { open_item, new_item, 'Cancel' }, function(choice)
            if choice == open_item then
              return open_feature(path, ex, on_done)
            end
            if choice == new_item and not prep.problem then
              return confirm_start(path, prep, on_done)
            end
            local why = choice == new_item and prep.problem or 'cancelled at the confirmation'
            local out = workspaces.refuse('start', prep.repo.main_checkout, prep.name, why,
              choice == new_item and 'refused' or 'cancelled')
            say(choice == new_item and ('Cannot start ' .. prep.name .. ': ' .. agents.sanitize(why))
              or 'New feature cancelled; nothing was created.')
            return done_with(on_done, out)
          end)
      end
      if prep.problem then
        local out = workspaces.refuse('start', prep.repo.main_checkout, prep.name, prep.problem)
        say('Cannot start ' .. prep.name .. ': ' .. agents.sanitize(prep.problem))
        return done_with(on_done, out)
      end
      confirm_start(path, prep, on_done)
    end)
  end)
end

local function run_open(path, fid, opts, on_done)
  acting(function(k)
    workspaces.open(path, fid, opts, k)
  end, function(out)
    if out.result == 'ok' and #out.steps == 1 then
      return after_action(out, nil, 'Focused the workspace of ' .. fid .. '.', on_done)
    end
    local focus = out.status and out.status.registered and out.status.worktree
    if focus then
      S.expanded['p:' .. focus] = true
    end
    after_action(out, nil, nil, on_done)
  end)
end

--- w: open the feature under the cursor in its workspace (FR-006).
function M.open_workspace(on_done)
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to open it in a workspace')
    return done_with(on_done)
  end
  if not gate(row.path) then
    return done_with(on_done)
  end
  open_feature(row.path, row.fid, on_done)
end

--- Open `fid` of the project at `path` in its workspace, confirming what
--- would be created (FR-006). Used by w, and by n for an unfinished feature.
function open_feature(path, fid, on_done)
  workspaces.inspect(path, fid, vim.list_slice(S.order), function(info)
    if info.error then
      say('Cannot open ' .. fid .. ': ' .. agents.sanitize(info.error))
      return done_with(on_done)
    end
    local st, repo = info.status, info.repo
    if (st.summary == 'complete' and not st.label_mismatch) or st.main then
      return run_open(path, fid, {}, on_done)
    end
    local base = repo.base_default
    local function ask()
      local lines = { string.format('Open %s in a workspace?', fid) }
      for _, p in ipairs(workspaces.open_plan(repo, st, { base = base })) do
        lines[#lines + 1] = '  ' .. p.text
      end
      local items
      if st.label_mismatch then
        lines[#lines + 1] = string.format('  Feature tag "%s" set by hand (does not match %s)', agents.sanitize(st.label_mismatch), fid)
        items = { 'Keep tag', 'Replace tag' }
      else
        items = { 'Open' }
      end
      if not st.branch then
        items[#items + 1] = 'Change base…'
      end
      items[#items + 1] = 'Cancel'
      confirm_select(lines, string.format('Open %s?', fid), items, function(choice)
        if choice == nil or choice == 'Cancel' then
          local out = workspaces.refuse('open', repo.main_checkout, fid, 'cancelled at the confirmation', 'cancelled')
          say('Open in workspace cancelled; nothing was changed.')
          return done_with(on_done, out)
        end
        if choice == 'Change base…' then
          return vim.ui.input({ prompt = 'Base branch: ', default = base }, function(b)
            if b and repo.branch_set[vim.trim(b)] then
              base = vim.trim(b)
            elseif b then
              say('No local branch named ' .. agents.sanitize(b) .. '; base unchanged.')
            end
            ask()
          end)
        end
        run_open(path, fid, { base = base, replace_label = choice == 'Replace tag' }, on_done)
      end)
    end
    ask()
  end)
end

--- A: start the configured agent in the feature's workspace (FR-007).
function M.start_agent(on_done)
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to start an agent')
    return done_with(on_done)
  end
  if not gate(row.path) then
    return done_with(on_done)
  end
  local repo = S.repos[row.path]
  local main = repo and repo.main_checkout or row.path
  local cfg, why = workspaces.agent_config(main)
  if not cfg then
    say(why and ('Agent configuration is invalid: ' .. why)
      or "No agent configured: set vim.g.specforge = { agent = { kind = '<Herdr agent kind>' } } in your config")
    return done_with(on_done)
  end
  local fid = row.fid
  -- Say at once when there is no workspace, before asking (008 dogfooding).
  -- Read Git and Herdr fresh: the dashboard's copy may predate a workspace
  -- that was just created. workspaces.start_agent checks again.
  workspaces.inspect(row.path, fid, vim.list_slice(S.order), function(info)
    if info.status and not info.status.workspace then
      say(fid .. ' has no workspace yet: press w to open one, then A to start an agent in it.', vim.log.levels.WARN)
      return done_with(on_done)
    end
    vim.ui.select({ 'Start agent', 'Cancel' }, {
      prompt = string.format('Start agent %s in the workspace of %s?', cfg.kind, fid),
    }, function(choice)
      if choice ~= 'Start agent' then
        local out = workspaces.refuse('start_agent', main, fid, 'cancelled at the confirmation', 'cancelled')
        say('Start agent cancelled.')
        return done_with(on_done, out)
      end
      say('Starting agent ' .. cfg.kind .. ' for ' .. fid .. '…')
      acting(function(k)
        workspaces.start_agent(row.path, fid, k)
      end, function(out)
        after_action(out, nil, out.result == 'ok' and ('Started agent ' .. cfg.kind .. ' for ' .. fid .. '.') or nil, on_done)
      end)
    end)
  end)
end

--- X: close the feature's workspace and remove its worktree (FR-008).
function M.close_workspace(on_done)
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to close its workspace')
    return done_with(on_done)
  end
  if not gate(row.path) then
    return done_with(on_done)
  end
  local fid = row.fid
  local function confirm(name, k, label_only, ignored)
    local lines
    if label_only then
      lines = { 'Remove the feature tag ' .. name .. ' from its workspace? The workspace stays open; nothing is removed.',
        '  Type the feature name to confirm: ' .. name }
    else
      lines = { 'Close ' .. name .. '? Its workspace is closed and its worktree removed; the branch is kept.' }
      if ignored and #ignored > 0 then
        local shown = vim.list_slice(ignored, 1, 10)
        lines[#lines + 1] = string.format('  Also deleted: %d git-ignored item%s: %s%s', #ignored,
          #ignored == 1 and '' or 's', table.concat(shown, ', '), #ignored > 10 and ', …' or '')
      end
      lines[#lines + 1] = '  Type the feature name to confirm: ' .. name
    end
    -- The name to type is at the end, so a prompt cut from the left keeps it.
    confirm_input(lines, (label_only and 'Remove tag, type: ' or 'Remove worktree, type: ') .. name .. ' ', k)
  end
  acting(function(k)
    workspaces.close(row.path, fid, confirm, k)
  end, function(out)
    if out.result == 'ok' then
      local text = out.worktree and not out.main_only
        and ('Closed ' .. fid .. ': workspace closed, worktree removed, branch kept.')
        or ('Removed the feature tag ' .. fid .. ' from its workspace; the workspace stays open.')
      return after_action(out, nil, text, on_done)
    end
    after_action(out, nil, nil, on_done)
  end)
end

local function move(delta)
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(win)[1]
  local count = vim.v.count1
  local lnum = cur
  local last = vim.api.nvim_buf_line_count(S.buf)
  while count > 0 do
    local probe = lnum + delta
    while probe >= 1 and probe <= last and not S.rows[probe] do
      probe = probe + delta
    end
    if probe < 1 or probe > last then
      break
    end
    lnum = probe
    count = count - 1
  end
  vim.api.nvim_win_set_cursor(win, { lnum, 0 })
end
M._move = move

function M.close()
  if is_open() then
    vim.api.nvim_buf_delete(S.buf, { force = true })
  end
end

---------------------------------------------------------------------------
-- Opening (T004)
---------------------------------------------------------------------------

-- The colour legend (`?`): a small float over the dashboard, each sample in
-- its own style, so it also shows what the current theme does with it.
function M.open_legend()
  local lines, marks = ui.legend()
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  ui.apply(buf, marks)
  local host = dashboard_win() or 0
  local hw, hh = vim.api.nvim_win_get_width(host), vim.api.nvim_win_get_height(host)
  local w, h = math.min(width + 2, math.max(hw - 4, 20)), math.min(#lines, math.max(hh - 2, 3))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'win',
    win = host,
    row = math.max(math.floor((hh - h) / 2) - 1, 0),
    col = math.max(math.floor((hw - w) / 2), 0),
    width = w,
    height = h,
    style = 'minimal',
    border = 'rounded',
    title = ' colours ',
  })
  local function close()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  for _, k in ipairs({ 'q', '?', '<Esc>' }) do
    vim.keymap.set('n', k, close, { buffer = buf, nowait = true, silent = true })
  end
  vim.api.nvim_create_autocmd('WinLeave', { buffer = buf, once = true, callback = close })
  return win, buf
end

local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://dashboard')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('j', function() move(1) end, 'Next row')
  map('k', function() move(-1) end, 'Previous row')
  map('<CR>', function() M.activate() end, 'Expand or open')
  map('f', function() M.focus_selected() end, 'Focus agent pane in Herdr')
  map('n', function() M.new_feature() end, 'Start a new feature in its own workspace')
  map('w', function() M.open_workspace() end, 'Open the feature in its workspace')
  map('A', function() M.start_agent() end, 'Start the configured agent for the feature')
  map('X', function() M.close_workspace() end, 'Close the feature workspace')
  map('a', M.prompt_register, 'Register checkout')
  map('d', M.prompt_discover, 'Discover projects')
  map('r', function() M.refresh() end, 'Refresh registered projects')
  map('x', M.remove_selected, 'Remove project from registry')
  map('v', function() require('specforge.vocabulary').open() end, 'Open vocabulary list')
  map('i', function() M.open_inbox() end, 'Open the inbox')
  map('L', function() M.open_audit() end, 'Open the audit trail')
  map('R', function() require('specforge.rules').open_view(dashboard_win()) end, 'Open the reply rules')
  map('?', function() M.open_legend() end, 'Show what the colours mean')
  map('q', M.close, 'Close dashboard')
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      S.session = S.session + 1 -- invalidate in-flight work
      -- Feature 007 (R5): the watcher takes over the connection and the
      -- inbox keeps its items; the inbox and audit views close. Without
      -- watching, the inbox stops as in 006. Closing releases the action
      -- token (herdr.stop).
      herdr.stop()
      S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
      S.build_token = S.build_token + 1
      S.buf = nil
      S.rows = {}
      for _, p in pairs(S.projects) do
        p.refreshing = false
      end
      inbox.close_views()
      inbox.handover()
      local watch = require('specforge.watch')
      watch.start()
      if not watch.running() then
        inbox.stop()
      end
    end,
  })
  return buf
end

--- Show the dashboard in the current window without line numbers or a sign
--- column. Window-local values (:setlocal) leave other buffers unaffected.
local function show_in_current_window()
  vim.api.nvim_win_set_buf(0, S.buf)
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0', statuscolumn = '' }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = 0 })
  end
end

--- Open (or focus) the dashboard. A new opening reloads membership and
--- refreshes every registered project once; focusing does not refresh.
function M.open(on_done)
  if is_open() then
    local win = vim.fn.bufwinid(S.buf)
    if win ~= -1 then
      vim.api.nvim_set_current_win(win)
    else
      show_in_current_window()
    end
    if on_done then
      on_done(false)
    end
    return S.buf
  end
  S.session = S.session + 1
  S.buf = create_buffer()
  show_in_current_window()
  reload_membership()
  S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
  -- Feature 007 (R5): one connection at a time.
  require('specforge.watch').stop()
  herdr.start(on_herdr_change(S.session))
  M.refresh(function()
    if on_done then
      on_done(true)
    end
  end)
  return S.buf
end

--- Reset module state (tests only).
function M._reset()
  M.close()
  require('specforge.watch').stop()
  stop_herdr()
  S.session = S.session + 1
  S.members, S.order, S.registry_errors = {}, {}, {}
  S.projects, S.expanded, S.item_errors, S.messages, S.rows = {}, {}, {}, {}, {}
  S.repos, S.focus_id, S.focus_alt, S.agent_warned = {}, nil, nil, {}
  S.pending, S.acting = nil, false
  S.refreshes = 0
end

M._current_row = current_row

-- Feature 006: redraw on inbox changes; the inbox view shows the Herdr line.
inbox.on_change('dashboard', function()
  if is_open() then
    render()
  end
end)
inbox.herdr_state = function()
  return herdr_live(), herdr_line()
end

return M
