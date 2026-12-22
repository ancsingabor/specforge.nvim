-- Read-only scratch dashboard: rendering, keyboard actions and refresh
-- lifecycle. Observations live in memory for the editor session. While it
-- is open it also observes Herdr (Feature 004): a Herdr status line, agent
-- rows under each feature, a "Feature unknown" group, and the f key that
-- focuses an agent's pane. Agent state lives only while the buffer exists.
-- Feature 005 adds feature workspaces: a Workspace row under each feature
-- and the keys n (new feature), w (open in workspace), A (start agent) and
-- X (close workspace). Git is read through specforge.workspaces, read-only.
-- Feature 006 adds the Human Inbox: an "Inbox (N)" section at the top while
-- agents are blocked, and the keys i (inbox view) and L (audit trail). Both
-- views open in a split below the dashboard and close with it.
-- Feature 007 lists waiting agents (?) in the same section, with the
-- judge's marks and its "Judge replied" lines, and hands the Herdr
-- connection to specforge.watch while the dashboard is closed; R opens the
-- reply rules view (specforge.rules).
-- Feature 010 (Project Tree): registered folders are grouped by their Git
-- common directory (R2, FR-001–FR-003). The main checkout is the project
-- row (id p:<main>); registered linked worktrees are nested `worktree` rows
-- (id p:<path>), each listing only its own, changed or agent-bearing
-- features (R3, FR-004). A missing folder is a `missing` row (id m:<path>),
-- placed from Git's record or the layout cache (R4, FR-007, FR-008).
-- Folders Git cannot read stay flat (FR-016). Project, worktree and flat
-- rows and the header roll up their agents by state (R5, FR-009–FR-012).
-- Feature 017: a project's linked worktrees that are not registered but
-- have an own feature are dimmed `unregistered` rows (id u:<path>); a
-- registers one, D all of them, after a confirmation. A on a feature
-- without a workspace opens it and starts the agent in its first pane.
local observer = require('specforge.observer')
local registry = require('specforge.registry')
local reader = require('specforge.reader')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local workspaces = require('specforge.workspaces')
local hcore = require('specforge.hcore')
local inbox = require('specforge.inbox')
local audit = require('specforge.audit')
local ui = require('specforge.ui')
local layout = require('specforge.layout')

local M = {}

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
  repos = {}, -- checkout path -> workspaces.read_repo result (read on every refresh, 010 R1)
  focus_id = nil, -- row to put the cursor on at the next render that shows it
  agent_warned = {}, -- invalid agent configurations already reported
  pending = nil, -- lines of the confirmation now open, shown at the top
  acting = false, -- a confirmed action is running
  layout = {}, -- 010 R4: path -> { common_dir, main_checkout, branch } of the last read (layout.lua)
  -- Feature 016 (data-model.md, "Refresh request"): refresh_all's state.
  refresh_running = nil, -- nil | 'registry' | 'full'
  refresh_again = nil, -- the strongest kind asked for while one runs
  refresh_waiters = {}, -- on_done callbacks of the coalesced run
  last_full = nil, -- uv.now() when the last full refresh (or the opening) finished
  registry_watch = nil, -- the registry.watch subscription while open
  -- Feature 017 (data-model.md, "Unregistered worktree"): main checkout ->
  -- list of { path, branch, current, own, main }, re-read after every Git read.
  unregistered = {},
  unreg_token = 0,
  unreg_scheduled = false,
}
M._state = S

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function fmt_time(t)
  return t and os.date('%Y-%m-%d %H:%M:%S', t) or 'never'
end

--- Feature 016 (data-model.md, "Data age"): how old a time is, in words.
--- Wall-clock seconds, so time asleep counts.
local function age_text(t)
  local d = os.time() - t
  if d < 60 then
    return 'just now'
  elseif d < 3600 then
    return math.floor(d / 60) .. ' min ago'
  elseif d < 48 * 3600 then
    return math.floor(d / 3600) .. ' h ago'
  end
  return math.floor(d / 86400) .. ' d ago'
end
M._age_text = age_text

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

--- Feature 012 (research R4): the registered checkout that contains the
--- folder the dashboard was opened from, or nil. The deepest match wins, so
--- a worktree nested in its main checkout is preferred.
local function cwd_checkout()
  local cwd = S.open_cwd
  if not cwd then
    return nil
  end
  local best
  for _, path in ipairs(S.order) do
    if (cwd == path or cwd:sub(1, #path + 1) == path .. '/') and (not best or #path > #best) then
      best = path
    end
  end
  return best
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

--- A checkout's status text. Feature 016 (FR-007): while its read failed
--- or is pending, the observation time is its age, and the 0-based byte
--- range of that age text is returned for the SpecForgeStale mark.
local function project_status(p)
  if p.refreshing and not p.obs and not p.error then
    return 'refreshing…'
  end
  local parts = {}
  local stale_from, stale_to
  if p.obs then
    if p.refreshing or p.error then
      local word = 'observed ' .. age_text(p.obs.time)
      stale_from, stale_to = 0, #word
      parts[#parts + 1] = word
    else
      parts[#parts + 1] = 'observed ' .. fmt_time(p.obs.time)
    end
  end
  if p.error then
    parts[#parts + 1] = (p.obs and 'OUTDATED — ' or 'UNAVAILABLE — ') .. p.error
  end
  if p.refreshing then
    parts[#parts + 1] = 'refreshing…'
  end
  return table.concat(parts, ' · '), stale_from, stale_to
end

local rollup -- forward (defined below; the header counts agents, 010 R5)

--- The Herdr line and its style marks (relative to the line's start).
local function herdr_line_marks()
  local h = S.herdr
  if not h or h.status == 'connecting' then
    return 'Herdr: connecting…', {}
  end
  local v = agents.sanitize(h.version or '?')
  if h.status == 'live' then
    local a = S.agents
    local total = a and a.total or 0
    local line = string.format('Herdr %s · live · %d agent%s', v, total, total == 1 and '' or 's')
    local marks = {}
    -- Feature 010 (R5, analysis I2): the counts cover the same agents as the
    -- total (registered checkouts plus those outside), so they add up to it.
    if a and total > 0 then
      local counts, cmarks = rollup(S.order, a.outside_views)
      if counts ~= 'none' then
        for _, m in ipairs(cmarks) do
          marks[#marks + 1] = { m[1] + #line + 2, m[2] + #line + 2, m[3] }
        end
        line = line .. ': ' .. counts
      end
    end
    if a and a.outside > 0 then
      line = line .. string.format(' · %d outside registered projects', a.outside)
    end
    -- Feature 016 (FR-007): a re-read is pending, so the counts may be old.
    if S.stale and h.confirmed_at then
      local word = 'last read ' .. age_text(h.confirmed_at)
      line = line .. ' · '
      marks[#marks + 1] = { #line, #line + #word, ui.STALE }
      line = line .. word
    end
    return line, marks
  elseif h.status == 'uncertain' then
    local line = string.format('Herdr %s · UNCERTAIN — %s', v, agents.sanitize(h.reason))
    local at = #string.format('Herdr %s · ', v)
    local warn = { at, at + #'UNCERTAIN —', ui.WARN } -- Feature 019 (FR-014)
    if h.confirmed_at then
      local word = 'last read ' .. age_text(h.confirmed_at)
      line = line .. ' · '
      return line .. word, { warn, { #line, #line + #word, ui.STALE } }
    end
    return line, { warn }
  end
  return string.format('Herdr: %s — %s', h.status, agents.sanitize(h.reason)), {}
end

local function herdr_line()
  return (herdr_line_marks())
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

--- 008's word for a Herdr state without counts, or nil while the agents
--- are observed and certain.
local function herdr_word()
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
  return nil
end

--- Feature 012: the Herdr app's agents were read and there is at least one.
local function app_observed()
  return S.app ~= nil and #S.app.panes > 0
end

--- herdr_word, except that agents read from the Herdr app are counted
--- while the TUI is not observed (US3 scenario 4).
local function counts_word()
  local word = herdr_word()
  if word and word ~= 'uncertain' and app_observed() then
    return nil
  end
  return word
end

local function agent_summary(path, fid)
  local word = counts_word()
  if word then
    return word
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
--- (008; Feature 019 row grammar, contracts/ui.md): `<name> · tab <n>
--- ["<label>"][ · <k> panes] · <state>`, the state word in its style, and
--- the dimmed "· Herdr: <label>" suffix when the agent's Herdr workspace is
--- named differently from its feature (FR-016). No raw Herdr IDs (R4).
local function agent_text(v, tail)
  local name = agents.sanitize(v.name)
  local marks = { { 0, #name, ui.PANE } }
  local text = name .. ' · '
  -- A Herdr-app agent has no Herdr TUI tab; its row ends with "· app".
  if not agents.is_app(v) then
    local tab = 'tab ' .. (v.tab_number and tostring(v.tab_number) or '?')
    if v.tab_label then
      tab = tab .. ' "' .. v.tab_label .. '"'
    end
    marks[#marks + 1] = { #text, #text + #tab, ui.TAB }
    text = text .. tab
    if v.tab_panes and v.tab_panes > 1 then
      text = text .. ' · ' .. v.tab_panes .. ' panes'
    end
    text = text .. ' · '
  end
  marks[#marks + 1] = { #text, #text + #v.state, ui.state_group(v.state) }
  text = text .. v.state
  if v.status_text then
    text = text .. '  "' .. agents.sanitize(v.status_text) .. '" (agent-reported)'
  end
  if rows_uncertain() then
    marks[#marks + 1] = { #text + 2, #text + 2 + #'UNCERTAIN —', ui.WARN }
    text = text .. '  UNCERTAIN — ' .. uncertain_reason()
  end
  if v.workspace_label and v.workspace_label ~= v.feature then
    local suffix = '  · Herdr: ' .. agents.sanitize(v.workspace_label, agents.WORKSPACE_LABEL_MAX)
    marks[#marks + 1] = { #text + 2, #text + #suffix, ui.DIM }
    text = text .. suffix
  end
  -- Feature 012 (US3 scenario 5): where it runs, when that is the app.
  if agents.is_app(v) then
    text = text .. ' · app'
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

--- Agent rows are shown: the TUI is observed, or Herdr-app agents were read.
local function agents_observed()
  return herdr_observed() or app_observed()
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

--- The Workspace row of a feature (contracts/dashboard.md, Lines; Feature
--- 019 row grammar: `workspace "<label>" · …`, no raw IDs), and its marks.
workspace_text = function(path, fid)
  if not herdr_live() then
    return 'workspace: not observed (' .. herdr_line() .. ')', {}
  end
  local repo = S.repos[path]
  if repo and repo.error then
    return 'workspace: ' .. agents.sanitize(repo.error), {}
  end
  local st = feature_status(path, fid)
  if not st then
    return 'workspace: reading Git…', {}
  end
  local text, marks = nil, {}
  if st.summary == 'none' then
    local hint, hm = ui.keys({ { 'w', 'workspace' } })
    text = 'workspace — none ('
    for _, m in ipairs(ui.cols(hm, #text)) do
      marks[#marks + 1] = m
    end
    text = text .. hint[1] .. ')'
  else
    local parts = {}
    local head = 'workspace'
    if st.workspace then
      local label = agents.sanitize(st.workspace.label)
      if label ~= '' then
        head = 'workspace "' .. label .. '"'
      end
    end
    marks[1] = { 0, #head, ui.WORKSPACE }
    if st.worktree then
      parts[#parts + 1] = agents.sanitize(workspaces.home_short(st.worktree))
    end
    if st.main then
      parts[#parts + 1] = 'main checkout'
    end
    if st.summary == 'complete' then
      parts[#parts + 1] = 'complete'
    else
      parts[#parts + 1] = 'missing: ' .. workspaces.part_text(st.missing) .. ' ([w] workspace)'
    end
    text = head .. ' · ' .. table.concat(parts, ' · ')
    local at = text:find('([w] workspace)', 1, true)
    if at then
      marks[#marks + 1] = { at, at + 3, ui.KEY }
      marks[#marks + 1] = { at + 4, at + 13, ui.KEY_ACTION }
    end
  end
  if st.mismatch then
    text = text .. ' · ⚠ Spec Kit current feature is ' .. agents.sanitize(st.mismatch) .. ', not specs/' .. fid
  end
  if st.label_mismatch then
    text = text .. ' · ⚠ feature tag "' .. agents.sanitize(st.label_mismatch) .. '" does not match branch ' .. fid
  end
  return text, marks
end

--- Feature 019 (FR-021, research R9): where the judge runs, per registered
--- project with the judge on, grouped: "judge: here (show for a) · in the
--- <label> tab (auto for b) · not started for c (starts at the next
--- finished turn)". nil when the judge is off everywhere.
local function judge_where(main)
  local h = require('specforge.judgelock').holder(main)
  if not h then
    return 'not_started'
  elseif h.mine then
    return 'here'
  end
  local snap = S.herdr and S.herdr.snapshot
  if h.pane_id and snap then
    local ws
    for _, p in ipairs(snap.panes or {}) do
      if p.pane_id == h.pane_id then
        ws = p.workspace_id
      end
    end
    for _, w in ipairs(ws and snap.workspaces or {}) do
      if w.workspace_id == ws then
        local label = agents.sanitize(w.label, agents.WORKSPACE_LABEL_MAX)
        return { tab = label ~= '' and label or nil, pid = h.pid }
      end
    end
  end
  return { pid = h.pid }
end
M._judge_where = judge_where

local function where_text(w)
  if w == 'here' then
    return 'here'
  elseif w == 'not_started' then
    return 'not started'
  elseif w.tab then
    return 'in the ' .. w.tab .. ' tab'
  end
  return 'in another SpecForge (PID ' .. tostring(w.pid) .. ')'
end

local function judge_header()
  local okp, policy = pcall(require, 'specforge.policy')
  if not okp then
    return nil
  end
  local groups, order, seen = {}, {}, {}
  local elsewhere = {}
  for _, path in ipairs(S.order) do
    local repo = S.repos[path]
    local main = type(repo) == 'table' and repo.main_checkout or path
    if not seen[main] then
      seen[main] = true
      local mode = policy.mode_for(main, main)
      if mode ~= 'off' then
        local w = judge_where(main)
        local key = where_text(w)
        if not groups[key] then
          groups[key] = { w = w, list = {} }
          order[#order + 1] = key
        end
        table.insert(groups[key].list, mode .. ' for ' .. name_of(main))
        if type(w) == 'table' then
          elsewhere[main] = w.pid
        end
      end
    end
  end
  S.judge_elsewhere = elsewhere
  if #order == 0 then
    return nil
  end
  local parts = {}
  for _, key in ipairs(order) do
    local g = groups[key]
    if g.w == 'not_started' then
      local names = vim.tbl_map(function(x)
        return (x:gsub('^%S+ for ', ''))
      end, g.list)
      parts[#parts + 1] = 'not started for ' .. table.concat(names, ', ') .. ' (starts at the next finished turn)'
    else
      parts[#parts + 1] = key .. ' (' .. table.concat(g.list, ', ') .. ')'
    end
  end
  return 'judge: ' .. table.concat(parts, ' · ')
end
M._judge_header = judge_header

---------------------------------------------------------------------------
-- Feature 010: the project tree (contracts/dashboard-tree.md)
---------------------------------------------------------------------------

-- Roll-up order (research R5): what needs the developer first.
local ROLLUP_ORDER = { 'blocked', 'waiting', 'working', 'idle', 'done', 'starting', 'unknown', 'ended' }

--- The agents of the checkouts `paths` (plus the views in `extra`) by
--- state: text and style marks relative to the text (FR-009–FR-012, R5).
--- An agent with an open 007 waiting item counts as waiting, every other
--- agent under its Herdr state. Only "<n> blocked", "<n> waiting" and
--- "<n> working" are styled (dogfooding 010: needs you now, needs an
--- answer, busy). Without observed, certain agents: 008's word, no counts.
rollup = function(paths, extra)
  local word = counts_word()
  if word then
    return word, {}
  end
  local waiting = {}
  for _, it in ipairs(inbox.items()) do
    if it.type == 'waiting' then
      waiting[it.pane_id] = true
    end
  end
  local counts = {}
  local function count(v)
    local st = waiting[v.pane_id] and 'waiting' or v.state
    counts[st] = (counts[st] or 0) + 1
  end
  local a = S.agents
  for _, p in ipairs(paths) do
    for _, list in pairs(a and a.by_feature[p] or {}) do
      for _, v in ipairs(list) do
        count(v)
      end
    end
    for _, v in ipairs(a and a.unknown[p] or {}) do
      count(v)
    end
  end
  for _, v in ipairs(extra or {}) do
    count(v)
  end
  local text, marks = '', {}
  local order = vim.list_slice(ROLLUP_ORDER)
  for st in pairs(counts) do
    if not vim.tbl_contains(order, st) then
      order[#order + 1] = st -- a state this version does not know, last
    end
  end
  for _, st in ipairs(order) do
    if counts[st] then
      local part = counts[st] .. ' ' .. st
      if text ~= '' then
        text = text .. ', '
      end
      if st == 'blocked' or st == 'waiting' or st == 'working' then
        marks[#marks + 1] = { #text, #text + #part, ui.state_group(st) }
      end
      text = text .. part
    end
  end
  return text ~= '' and text or 'none', marks
end

--- Git output (paths, branch names) made one-line and safe, kept whole.
local function safe(text)
  return agents.sanitize(text, 4096)
end

--- The worktree entry of `path` in its repository read, or nil.
local function worktree_entry(repo, path)
  for _, w in ipairs(type(repo) == 'table' and repo.worktrees or {}) do
    if w.path == path then
      return w
    end
  end
  return nil
end

--- Group the registered folders as Git lays them out (research R2, R4).
--- Returns the top entries in display order:
---   { kind = 'repo', main, main_registered, repo, members, worktrees, missing }
---   { kind = 'flat', path }
---   { kind = 'missing', path, branch }
--- A missing entry (also inside a repo) is { path, branch, git_record }.
local function tree()
  local top, by_key, missing, rest = {}, {}, {}, {}
  for _, path in ipairs(S.order) do
    local repo = S.repos[path]
    if not vim.uv.fs_stat(path) then
      missing[#missing + 1] = path
    elseif type(repo) == 'table' and not repo.error and worktree_entry(repo, path) then
      local g = by_key[repo.common_dir]
      if not g then
        g = { kind = 'repo', main = repo.main_checkout, main_registered = false, repo = repo, members = {},
          worktrees = {}, missing = {} }
        by_key[repo.common_dir] = g
        top[#top + 1] = g
      end
      g.members[#g.members + 1] = path
      if path == repo.main_checkout then
        g.repo = repo
      else
        g.worktrees[#g.worktrees + 1] = path
      end
    else
      rest[#rest + 1] = path
    end
  end
  -- Review 1 S1: "registered" comes from the registry, not from the main
  -- checkout's own Git read. A registered main checkout whose read is
  -- pending or failed stays the group's project row (with its status), so
  -- it is never shown twice nor called unregistered.
  local mains = {}
  for _, g in ipairs(top) do
    g.main_registered = S.members[g.main] == true and vim.uv.fs_stat(g.main) ~= nil
    if g.main_registered then
      mains[g.main] = g
      if not vim.tbl_contains(g.members, g.main) then
        table.insert(g.members, 1, g.main)
      end
    end
  end
  for _, path in ipairs(rest) do
    if not mains[path] then
      top[#top + 1] = { kind = 'flat', path = path }
    end
  end
  for _, path in ipairs(missing) do
    local placed = false
    for _, g in ipairs(top) do
      local w = g.kind == 'repo' and worktree_entry(g.repo, path)
      if w then
        g.missing[#g.missing + 1] = { path = path, branch = w.branch, git_record = w.prunable == true }
        placed = true
        break
      end
    end
    local cached = not placed and S.layout[path]
    if cached and by_key[cached.common_dir] then
      table.insert(by_key[cached.common_dir].missing, { path = path, branch = cached.branch })
      placed = true
    end
    if not placed then
      top[#top + 1] = { kind = 'missing', path = path, branch = cached and cached.branch or nil }
    end
  end
  for _, g in ipairs(top) do
    if g.kind == 'repo' then
      table.sort(g.worktrees)
      table.sort(g.missing, function(a, b)
        return a.path < b.path
      end)
    end
  end
  table.sort(top, function(a, b)
    return (a.main or a.path) < (b.main or b.path)
  end)
  return top
end
M._tree = tree

--- Which of a linked worktree's features it lists (FR-004, research R3):
--- (a) its own (branch, Spec Kit current feature, reserved), (b) changed on
--- its branch, (c) with an agent placed there (only while observed).
--- Returns the list, the set of ids listed only for (b), and a note when
--- the changes could not be read.
local function worktree_features(path, obs)
  local repo = S.repos[path]
  local w = worktree_entry(repo, path) or {}
  local self = type(repo) == 'table' and repo.self or {}
  local changed = {}
  for _, id in ipairs(self.changed or {}) do
    changed[id] = true
  end
  local list, changed_only = {}, {}
  for _, f in ipairs(obs.features) do
    local own = f.reserved or f.id == w.branch or w.current == 'specs/' .. f.id
    local has_agents = agents_observed() and #feature_agents(path, f.id) > 0
    if own or changed[f.id] or has_agents then
      list[#list + 1] = f
      if not own and not has_agents then
        changed_only[f.id] = true
      end
    end
  end
  local note = self.changed_error and ('changes not computed: ' .. agents.sanitize(self.changed_error)) or nil
  return list, changed_only, note
end

--- The Herdr workspace of a checkout, as the worktree row says it.
local function checkout_workspace(path)
  if not herdr_live() or not S.herdr.snapshot then
    return 'not observed'
  end
  for _, ws in ipairs(S.herdr.snapshot.workspaces or {}) do
    local cp = type(ws.worktree) == 'table' and ws.worktree.checkout_path or nil
    if type(cp) == 'string' and (workspaces.canonical(cp) or cp) == path then
      -- Review 1 B3 (FR-013): the label, never the raw workspace ID.
      local label = agents.sanitize(ws.label)
      return label ~= '' and ('workspace "' .. label .. '"') or 'workspace (no name)', true
    end
  end
  return 'no workspace'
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
  --- A row's text followed by " · agents: <roll-up>", with the marks.
  local function with_rollup(text, paths)
    local counts, cmarks = rollup(paths)
    text = text .. ' · agents: '
    return text .. counts, shift(cmarks, #text)
  end
  local win = S.buf and vim.fn.bufwinid(S.buf) or -1
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  -- Feature 019 (FR-001): a part under a titled separator, one empty line
  -- around it. Separator lines have no row, so j/k skip them.
  local function part(title)
    if #lines > 0 and lines[#lines] ~= '' then
      add('')
    end
    local l, m = ui.separator(title, width)
    add(l, nil, ui.cols(m))
    add('')
  end
  --- Lines from a helper (ui.keys, …) with their marks.
  local function add_all(ls, ms)
    for i, l in ipairs(ls) do
      local lm = {}
      for _, m in ipairs(ms or {}) do
        if m.line == i - 1 then
          lm[#lm + 1] = { m.col_start, m.col_end, m.group }
        end
      end
      add(l, nil, lm)
    end
  end
  add('SpecForge — Spec Kit projects (read-only)')
  -- Feature 019 (FR-015): the hints from ui.VIEW_KEYS, two groups.
  for _, g in ipairs(ui.VIEW_KEYS.Dashboard) do
    add_all(ui.keys(g, width))
  end
  do
    local hl, hlm = herdr_line_marks()
    add(hl, nil, hlm)
  end
  -- Feature 019 (FR-021): where the judge runs.
  do
    local jt = judge_header()
    if jt then
      for i, l in ipairs(ui.wrap(jt, width, '', '  ')) do
        local _ = i
        add(l, nil, { { 0, #l, ui.JUDGE } })
      end
    end
  end
  -- Feature 013 (contracts/usage-view.md): today's SpecForge model calls.
  do
    local ok, line = pcall(function()
      return require('specforge.usage').header_line()
    end)
    add(ok and line or 'SpecForge model calls today: unavailable')
  end
  -- Feature 012: with the TUI not live, the app's agents get their own line.
  if not herdr_live() and app_observed() and S.agents then
    local n = #S.app.panes
    local counts, cmarks = rollup(S.order, S.agents.outside_views)
    local line = string.format('Herdr app · %d agent%s (read-only): ', n, n == 1 and '' or 's')
    add(line .. counts, nil, vim.tbl_map(function(m)
      return { m[1] + #line, m[2] + #line, m[3] }
    end, cmarks))
  end
  -- Review 1 S4: a blocked app agent counts as "needs you", but the inbox
  -- cannot answer it; say so, with the TUI live or not (US3 scenario 3).
  if app_observed() then
    local blocked = 0
    for _, p in ipairs(S.app.panes) do
      blocked = blocked + (p.agent_status == 'blocked' and 1 or 0)
    end
    if blocked > 0 then
      add(string.format('%d Herdr-app agent%s blocked: answer in the Herdr app; SpecForge cannot answer %s yet', blocked,
        blocked == 1 and '' or 's', blocked == 1 and 'it' or 'them'))
    end
  end
  if S.open_cwd and not cwd_checkout() then
    local t, tm = ui.with_keys('This folder is not a registered Spec Kit project', { { 'a', 'add' } })
    add(t, nil, tm)
  end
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
  local function fit(l)
    if vim.fn.strdisplaywidth(l) > width then
      return vim.fn.strcharpart(l, 0, math.max(1, width - 1)) .. '…'
    end
    return l
  end
  if #waiting > 0 or #replied > 0 then
    part(string.format('Inbox (%d)', #waiting))
    for _, it in ipairs(waiting) do
      local text, qcol = inbox.line_for(it)
      local lmarks = { { 2, 2 + #inbox.mark(it), inbox.mark_group(it) } }
      local shown = fit('  ' .. text)
      add(shown, { kind = 'inbox', id = 'i:' .. it.pane_id, pane_id = it.pane_id }, lmarks)
      if qcol then
        -- Feature 019 (FR-003): the excerpt line carries the band and its bar.
        marks[#marks + 1] = { line = #lines - 1, band = true, bar = '▌', bar_group = ui.QUESTION_BAR }
      end
    end
    for i, r in ipairs(replied) do
      if i > 3 then
        break
      end
      local secs = math.floor((vim.uv.now() - r.time) / 1000)
      local age = secs < 60 and (secs .. 's') or (math.floor(secs / 60) .. 'm')
      local head = string.format('  Judge replied to %s (%s) with ', r.agent or 'agent', agents.sanitize(r.feature))
      local id, rm = ui.rule_ref(agents.sanitize(r.rule or '?'))
      local lm = { { 2, 7, ui.JUDGE }, { #head, #head + #agents.sanitize(r.rule or '?'), ui.JUDGE } }
      for _, m in ipairs(ui.cols(rm, #head)) do
        lm[#lm + 1] = m
      end
      add(fit(head .. id .. ' ' .. age .. ' ago'), nil, lm)
    end
  end
  part('Projects')
  if #S.order == 0 then
    local t, tm = ui.with_keys('No projects registered. Add a checkout, or discover projects under a folder you approve',
      { { 'a', 'add' }, { 'd', 'discover' } })
    add(t, nil, tm)
  end

  --- One checkout's expanded body, `depth` levels (4 spaces each) deeper
  --- than 001's layout. filter (a linked worktree): features(path, obs)
  --- returns the listed features, the changed-only set and a note.
  --- below (Feature 017, a main checkout): the number of distinct own
  --- features of the project's linked worktrees, registered or not.
  local function checkout_body(path, depth, filter, below)
    local pad = string.rep(' ', 4 * depth)
    local p = project(path)
    local obs = p.obs
    if not obs then
      add(pad .. '    ' .. (p.error and ('No observation available: ' .. p.error) or 'Not observed yet.'))
    else
      local features, changed_only, note = obs.features, {}, nil
      if filter then
        features, changed_only, note = filter(path, obs)
      else
        local c = obs.constitution
        local cid = 'c:' .. path
        local ctext = string.format('%s    Constitution (project)  %s  %s%s', pad, c.rel, state_text(c),
          S.item_errors[cid] and ('  ERROR: ' .. S.item_errors[cid]) or '')
        add(ctext, { kind = 'artifact', id = cid, path = path, art = c }, { { #pad + 4, #ctext, ui.DIM } }) -- constitution stays Dim
      end
      if obs.features_error then
        local ftext = pad .. '    Features: ' .. (obs.features_retained and 'OUTDATED — ' or 'unavailable — ')
        add(ftext .. obs.features_error, nil,
          obs.features_retained and { { #pad + 14, #ftext - 1, ui.WARN } } or nil)
      end
      if note then
        add(pad .. '    ' .. note)
      end
      if #features == 0 and not obs.features_error then
        if filter then
          add(pad .. '    no feature for this branch')
        elseif below and below > 0 then
          add(pad .. string.format('    No features here; %d in worktrees below.', below)) -- Feature 017, FR-007
        else
          add(pad .. '    No features: no feature folders under specs/.')
        end
      end
      for _, f in ipairs(features) do
        local fid = 'f:' .. path .. '\0' .. f.id
        local fopen = S.expanded[fid]
        local head = string.format('%s    %s %s  ', pad, fopen and '▾' or '▸', f.id)
        local status, stale_word
        if f.reserved then
          status = f.phase
        elseif f.ok then
          -- Feature 016 (FR-007, Review 1 L3): while the checkout's read
          -- failed or is pending, the feature's time is shown as its age.
          local when = fmt_time(f.time)
          if (p.refreshing or p.error) and f.time then
            stale_word = 'observed ' .. age_text(f.time)
            when = age_text(f.time)
          end
          status = string.format('%s — %s · observed %s', f.phase,
            f.phase_known and 'evidence complete' or f.reason, when)
          if #f.missing > 0 then
            status = status .. ' · missing: ' .. table.concat(f.missing, ', ')
          end
        else
          status = 'UNAVAILABLE — ' .. f.error
        end
        if f.outdated then
          status = status .. ' · OUTDATED — ' .. f.outdated
        end
        if changed_only[f.id] then
          status = status .. ' · changed on this branch'
        end
        local fcol = #head - #f.id - 2
        local fmarks = { { fcol, fcol + #f.id, ui.FEATURE } } -- Feature 019: a plain id too
        if not rows_uncertain() then
          for _, v in ipairs(feature_agents(path, f.id)) do
            if v.state ~= 'ended' then
              fmarks[1] = { fcol, fcol + #f.id, ui.FEATURE_ACTIVE }
              break
            end
          end
        end
        if stale_word then
          local at = (head .. status):find(stale_word, #head + 1, true)
          if at then
            fmarks[#fmarks + 1] = { at - 1, at - 1 + #stale_word, ui.STALE }
          end
        end
        do -- Feature 019 (FR-014): OUTDATED — in the warning style
          local at = (head .. status):find('OUTDATED —', #head + 1, true)
          if at then
            fmarks[#fmarks + 1] = { at - 1, at - 1 + #'OUTDATED —', ui.WARN }
          end
        end
        add(head .. status .. ' · agents: ' .. agent_summary(path, f.id),
          { kind = 'feature', id = fid, path = path, fid = f.id }, fmarks)
        if fopen then
          local ipad = pad .. '        '
          if #f.artifacts == 0 and not f.reserved then
            add(ipad .. 'No artifacts could be listed.')
          end
          for _, art in ipairs(f.artifacts) do
            local aid = 'a:' .. path .. '\0' .. art.rel
            local atext = string.format('%s%-28s %s%s', ipad, art.label .. (art.phase and ' (' .. art.rel:match('[^/]+$') .. ')' or ''),
              state_text(art), S.item_errors[aid] and ('  ERROR: ' .. S.item_errors[aid]) or '')
            add(atext, { kind = 'artifact', id = aid, path = path, art = art }, { { #ipad, #atext, ui.PHASE_FILE } })
          end
          local wtext, wmarks = workspace_text(path, f.id)
          add(ipad .. wtext, { kind = 'workspace', id = 'w:' .. path .. '\0' .. f.id, path = path, fid = f.id },
            shift(wmarks, #ipad))
          if not agents_observed() then
            add(ipad .. 'Agents: not observed (' .. herdr_line() .. ')')
          else
            local list = feature_agents(path, f.id)
            if #list == 0 then
              add(ipad .. 'No agent is working on this feature.')
            end
            for _, v in ipairs(list) do
              local text, amarks = agent_text(v, '  [' .. (SOURCE_TEXT[v.source] or v.source) .. ']')
              add(ipad .. text, agent_row(v), shift(amarks, #ipad))
            end
          end
        end
      end
    end
    local unknown = agents_observed() and S.agents and S.agents.unknown[path]
    if unknown and #unknown > 0 then
      add(pad .. '    Feature unknown')
      for _, v in ipairs(unknown) do
        local text, amarks = agent_text(v, '  — ' .. agents.sanitize(v.reason))
        add(pad .. '        ' .. text, agent_row(v), shift(amarks, #pad + 8))
      end
    end
  end

  local function missing_row(m, pad, main)
    local text = string.format('%s✗ %s  %s  %s  missing — x removes it from SpecForge', pad,
      safe(name_of(m.path)), m.branch and safe(m.branch) or 'branch unknown', safe(m.path))
    if m.git_record and main then
      text = text .. ' · Git still lists it: run git worktree prune in ' .. safe(main)
    end
    -- Herdr may still place an agent whose pane was in the folder (dogfooding
    -- 010): show it here, so the header's total stays traceable.
    local lmarks
    if not counts_word() and rollup({ m.path }) ~= 'none' then
      text, lmarks = with_rollup(text, { m.path })
    end
    add(text, { kind = 'missing', id = 'm:' .. m.path, path = m.path }, lmarks)
  end

  for _, e in ipairs(tree()) do
    if e.kind == 'flat' then
      local path = e.path
      local pid = 'p:' .. path
      local open = S.expanded[pid]
      local repo = S.repos[path]
      local status, sfrom, sto = project_status(project(path))
      if type(repo) == 'table' and repo.error then
        status = status .. ' · ' .. safe(repo.error)
      end
      local head = string.format('%s %s  %s  ', open and '▾' or '▸', name_of(path), path)
      local text, tmarks = with_rollup(head .. status, { path })
      if sfrom then
        tmarks[#tmarks + 1] = { #head + sfrom, #head + sto, ui.STALE }
      end
      tmarks[#tmarks + 1] = { #'▸ ', #'▸ ' + #name_of(path), ui.PROJECT }
      add(text, { kind = 'project', id = pid, path = path }, tmarks)
      if open then
        checkout_body(path, 0, nil)
      end
    elseif e.kind == 'missing' then
      missing_row(e, '', nil)
    else
      local main = e.main
      local pid = 'p:' .. main
      local open = S.expanded[pid]
      local mw = e.repo.worktrees[1]
      local branch = safe(mw.branch or 'detached')
      local status, sfrom, sto = 'main checkout not registered (a to register)', nil, nil
      if e.main_registered then
        status, sfrom, sto = project_status(project(main))
      end
      local mrepo = e.main_registered and S.repos[main]
      if type(mrepo) == 'table' and mrepo.error then
        status = status .. ' · ' .. safe(mrepo.error)
      end
      local head = string.format('%s %s  %s  %s  ', open and '▾' or '▸', safe(name_of(main)), safe(main), branch)
      local pname = safe(name_of(main))
      local text, tmarks = with_rollup(head .. status, vim.list_extend(vim.list_slice(e.members),
        vim.tbl_map(function(m)
          return m.path
        end, e.missing)))
      if sfrom then
        tmarks[#tmarks + 1] = { #head + sfrom, #head + sto, ui.STALE }
      end
      tmarks[#tmarks + 1] = { #'▸ ', #'▸ ' + #pname, ui.PROJECT }
      -- The synthetic row of an unregistered main checkout has no path:
      -- n uses repo_path, x refuses it (R2.4, R6).
      add(text, e.main_registered and { kind = 'project', id = pid, path = main }
        or { kind = 'project', id = pid, repo_path = e.members[1] }, tmarks)
      -- Feature 017: unregistered feature worktrees of this project, and
      -- the distinct own features of all its linked worktrees (FR-007).
      local unreg, below = {}, 0
      do
        local ids = {}
        for _, path in ipairs(e.worktrees) do
          for _, id in ipairs(workspaces.own_features(worktree_entry(S.repos[path], path))) do
            ids[id] = true
          end
        end
        for _, u in ipairs(S.unregistered[main] or {}) do
          if not S.members[u.path] then
            unreg[#unreg + 1] = u
            for _, id in ipairs(u.own) do
              ids[id] = true
            end
          end
        end
        below = vim.tbl_count(ids)
      end
      if open then
        if e.main_registered then
          checkout_body(main, 0, nil, below)
        end
        for _, path in ipairs(e.worktrees) do
          local wid = 'p:' .. path
          local wopen = S.expanded[wid]
          local w = worktree_entry(S.repos[path], path) or {}
          local p = project(path)
          local ws_text, ws_found = checkout_workspace(path)
          local text = string.format('    %s %s  %s  %s  ', wopen and '▾' or '▸', safe(name_of(path)),
            safe(w.branch or 'detached'), safe(path))
          local ws_at = #text
          text = text .. ws_text
          local sfrom, sto, head
          if p.error or (p.refreshing and not p.obs) then
            local status
            status, sfrom, sto = project_status(p)
            head = text .. ' · '
            text = head .. status
          end
          local wtext, wmarks = with_rollup(text, { path })
          if sfrom then
            wmarks[#wmarks + 1] = { #head + sfrom, #head + sto, ui.STALE }
          end
          if ws_found then
            wmarks[#wmarks + 1] = { ws_at, ws_at + #ws_text, ui.WORKSPACE }
          end
          add(wtext, { kind = 'worktree', id = wid, path = path }, wmarks)
          if wopen then
            checkout_body(path, 1, worktree_features)
          end
        end
        -- Feature 017 (FR-001a): one dimmed line, no marker, no body.
        for _, u in ipairs(unreg) do
          local utext = string.format('      %s  not registered · %d feature%s · ', safe(name_of(u.path)), #u.own,
            #u.own == 1 and '' or 's')
          local kl, km = ui.keys({ { 'a', 'add' }, { 'D', 'register_all' } })
          local umarks = { { 0, #utext, ui.UNREGISTERED } }
          vim.list_extend(umarks, ui.cols(km, #utext))
          utext = utext .. kl[1]
          add(utext, { kind = 'unregistered', id = 'u:' .. u.path, path = u.path, main = u.main, own = u.own },
            umarks)
        end
        for _, m in ipairs(e.missing) do
          missing_row(m, '    ', main)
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
    part('Messages')
    for _, m in ipairs(S.messages) do
      add('  ' .. m, nil, shift(ui.trailing_key_marks(m), 2)) -- Review 1 B4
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

M._build = build -- Feature 019: timed by tests/readable.lua (T064)

local function render()
  if not is_open() then
    return
  end
  local keep = current_row()
  -- Feature 012 (R4): a linked worktree's row shows inside its project, so
  -- open the project once Git has said where the checkout belongs.
  if S.cwd_expand then
    local path = cwd_checkout()
    if not path then
      S.cwd_expand = nil
    elseif S.repos[path] ~= nil then
      for _, e in ipairs(tree()) do
        if e.kind == 'repo' and vim.tbl_contains(e.worktrees, path) then
          S.expanded['p:' .. e.main] = true
        end
      end
      S.cwd_expand = nil
    end
  end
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
  local base = h and h.snapshot or nil
  if not is_open() or (not base and not S.app) then
    return
  end
  -- Feature 012: the Herdr app's agents join a shallow copy, never Herdr's
  -- own snapshot (contracts/app-agents.md, Merge).
  local snap = base or { panes = {}, agents = {}, workspaces = {} }
  if S.app then
    local copy = {}
    for k, v in pairs(snap) do
      copy[k] = v
    end
    copy.panes = vim.list_extend(vim.list_slice(snap.panes or {}), S.app.panes)
    copy.agents = vim.list_extend(vim.list_slice(snap.agents or {}), S.app.agents)
    snap = copy
  end
  S.build_token = S.build_token + 1
  local token, session = S.build_token, S.session
  local observations = {}
  for _, path in ipairs(S.order) do
    observations[path] = S.projects[path] and S.projects[path].obs or nil
  end
  agents.build(snap, vim.list_slice(S.order), observations, vim.env.HERDR_PANE_ID, S.seen, function(result)
    if S.session ~= session or S.build_token ~= token or not is_open() then
      return
    end
    S.agents, S.seen = result, result.seen
    if base and S.herdr and S.herdr.status == 'live' and S.herdr.snapshot == base then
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
  -- Feature 012 (FR-015): Herdr-app agents never enter the inbox or the judge.
  for path, t in pairs(result.by_feature) do
    for fid, list in pairs(t) do
      for _, v in ipairs(list) do
        if not agents.is_app(v) then
          views[#views + 1] = v
          placement[v.pane_id] = { project = path, feature = fid, main = main_of(path) }
        end
      end
    end
  end
  for path, list in pairs(result.unknown) do
    for _, v in ipairs(list) do
      if not agents.is_app(v) then
        views[#views + 1] = v
        placement[v.pane_id] = { project = path, main = main_of(path) }
      end
    end
  end
  for _, v in ipairs(result.outside_views or {}) do
    if not agents.is_app(v) then
      views[#views + 1] = v
    end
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
    if state.snapshot or S.app then
      rebuild_agents()
    else
      S.agents = nil
    end
    render()
  end
end

---------------------------------------------------------------------------
-- Herdr-app agents (Feature 012; contracts/app-agents.md)
---------------------------------------------------------------------------

M.APP_POLL_MS = 3000

--- One read of herdr-core. Keeps the last good result; after two failed
--- reads in a row the app's agents are dropped. Rebuilds on a change.
local function app_poll(session)
  if S.app_reading or S.session ~= session or not is_open() then
    return
  end
  -- Review 1 L2: each read has its own token; stopping the poll drops it,
  -- so a read in flight runs no further hc and its result is ignored.
  local token = {}
  S.app_reading = token
  local function current()
    return S.app_reading == token and S.session == session and is_open()
  end
  hcore.read(function(panes, list)
    if S.app_reading ~= token then
      return
    end
    S.app_reading = nil
    if S.session ~= session or not is_open() then
      return
    end
    local changed = false
    if panes then
      local new = { panes = panes, agents = list }
      changed = not vim.deep_equal(new, S.app)
      S.app, S.app_fails = new, 0
    else
      S.app_fails = (S.app_fails or 0) + 1
      if S.app_fails >= 2 and S.app then
        S.app, changed = nil, true
      end
    end
    if changed then
      if S.app or (S.herdr and S.herdr.snapshot) then
        rebuild_agents()
      else
        S.agents = nil
        render()
      end
    end
  end, current)
end

local function stop_app_poll()
  if S.app_timer then
    S.app_timer:stop()
    if not S.app_timer:is_closing() then
      S.app_timer:close()
    end
    S.app_timer = nil
  end
  S.app, S.app_fails, S.app_reading = nil, 0, nil
end

local function start_app_poll(session)
  stop_app_poll()
  S.app_timer = vim.uv.new_timer()
  S.app_timer:start(0, M.APP_POLL_MS, vim.schedule_wrap(function()
    app_poll(session)
  end))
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

--- Read Git for one checkout, read-only, whether or not Herdr runs (010
--- R1: the tree needs the common directory and the worktree list).
--- on_done() after.
--- Feature 017 (research R1, R2): after a Git read, read once more which
--- linked worktrees of each project are unregistered feature worktrees.
--- Coalesced: one pass per main-loop turn; a later pass drops an earlier
--- one's results.
local function read_unregistered_all()
  if S.unreg_scheduled then
    return
  end
  S.unreg_scheduled = true
  vim.schedule(function()
    S.unreg_scheduled = false
    if not is_open() then
      return
    end
    S.unreg_token = S.unreg_token + 1
    local token, session = S.unreg_token, S.session
    local fresh, seen, pending = {}, {}, 1
    local function step()
      pending = pending - 1
      if pending == 0 and S.session == session and token == S.unreg_token then
        S.unregistered = fresh
        render()
      end
    end
    for _, e in ipairs(tree()) do
      if e.kind == 'repo' and not seen[e.repo.common_dir] then
        seen[e.repo.common_dir] = true
        pending = pending + 1
        local main = e.main
        workspaces.read_unregistered(e.repo, S.members, function(list)
          fresh[main] = type(list) == 'table' and not list.error and list or {}
          step()
        end)
      end
    end
    step()
  end)
end
M._read_unregistered_all = read_unregistered_all

local function read_repo(path, on_done)
  local session = S.session
  workspaces.read_repo(path, function(repo)
    if S.session == session and S.members[path] then
      S.repos[path] = repo
      read_unregistered_all()
      apply_reserved(path)
      -- 010 R4: remember where the folder sits, so it is placed under its
      -- project if it goes missing. The cache only places missing rows, so
      -- a failed write is ignored.
      local w = not repo.error and worktree_entry(repo, path)
      if w then
        S.layout[path] = { common_dir = repo.common_dir, main_checkout = repo.main_checkout, branch = w.branch }
        pcall(layout.update, S.layout, S.members)
      end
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
      if S.session == session and S.members[path] then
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

--- Re-read the registry (or use a list just read) and replace the view.
--- Feature 016: what a removed checkout leaves behind goes with it.
local function reload_membership(entries, errors)
  if not entries then
    entries, errors = registry.list()
  end
  local before = S.members
  set_members(entries)
  S.registry_errors = errors
  for path in pairs(S.projects) do
    if not S.members[path] then
      S.projects[path] = nil
    end
  end
  for path in pairs(before) do
    if not S.members[path] then
      S.repos[path], S.expanded['p:' .. path], S.layout[path] = nil, nil, nil
    end
  end
  -- Feature 017: a worktree removed from the registry may be dimmed now.
  read_unregistered_all()
end

---------------------------------------------------------------------------
-- One refresh path (Feature 016, research R5; contracts/refresh.md)
---------------------------------------------------------------------------

local STRENGTH = { registry = 1, full = 2 }

--- 'full' (r, shown again): the registry, every checkout and Herdr.
--- 'registry' (the registry watch): the registry, then only the checkouts
--- added since the view was read; removed ones are dropped. A request while
--- one runs is coalesced into one more run of the stronger kind (FR-012).
local function refresh_all(kind, on_done)
  if not is_open() then
    if on_done then
      on_done()
    end
    return
  end
  if S.refresh_running then
    if not S.refresh_again or STRENGTH[kind] > STRENGTH[S.refresh_again] then
      S.refresh_again = kind
    end
    if on_done then
      table.insert(S.refresh_waiters, on_done)
    end
    return
  end
  S.refresh_running = kind
  local session = S.session
  local function finish()
    if S.session ~= session then
      if on_done then
        on_done()
      end
      return
    end
    S.refresh_running = nil
    if kind == 'full' then
      S.last_full = vim.uv.now()
    end
    if on_done then
      on_done()
    end
    local again = S.refresh_again
    if again then
      local waiters = S.refresh_waiters
      S.refresh_again, S.refresh_waiters = nil, {}
      refresh_all(again, function()
        for _, w in ipairs(waiters) do
          w()
        end
      end)
    end
  end
  if kind == 'full' then
    reload_membership()
    M.refresh(finish)
    herdr.refresh()
    return
  end
  local entries, errors = registry.list()
  local added, now = {}, {}
  for _, e in ipairs(entries) do
    now[e.path] = true
    if not S.members[e.path] then
      added[#added + 1] = e.path
    end
  end
  local removed = false
  for path in pairs(S.members) do
    if not now[path] then
      removed = true
    end
  end
  if #added == 0 and not removed then
    if not vim.deep_equal(errors, S.registry_errors) then
      S.registry_errors = errors
      render()
    end
    return finish()
  end
  reload_membership(entries, errors)
  local pending = #added + 1
  local function step()
    pending = pending - 1
    if pending == 0 then
      if S.session == session and is_open() then
        render()
        rebuild_agents()
      end
      finish()
    end
  end
  for _, path in ipairs(added) do
    refresh_one(path, step)
  end
  step()
end
M._refresh_all = refresh_all

M.SHOWN_COOLDOWN_MS = 10000

--- The dashboard was shown again (FocusGained while it is visible in the
--- current tab page, BufEnter on it, TabEnter into a tab page showing it):
--- a full refresh, at most once per SHOWN_COOLDOWN_MS (FR-001b, FR-005).
local function shown_again()
  if not is_open() then
    return
  end
  local here = {}
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    here[w] = true
  end
  local visible = false
  for _, w in ipairs(vim.fn.win_findbuf(S.buf)) do
    visible = visible or here[w] == true
  end
  if not visible or S.refresh_running == 'full' then
    return
  end
  if S.last_full and vim.uv.now() - S.last_full < M.SHOWN_COOLDOWN_MS then
    return
  end
  registry.rewatch()
  refresh_all('full')
end
M._shown_again = shown_again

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

--- Feature 017 (FR-001a): keys that act on a checkout or feature say what
--- to do on a dimmed (unregistered) row and do nothing else. True when the
--- cursor is on one.
local function on_unregistered(on_done)
  local row = current_row()
  if not (row and row.kind == 'unregistered') then
    return false
  end
  message(safe(name_of(row.path)) .. ' is not registered · ' .. ui.hint_text({ { 'a', 'add' }, { 'D', 'register_all' } }))
  render()
  if on_done then
    on_done()
  end
  return true
end

function M.activate(on_done)
  local row = current_row()
  if not row then
    return
  end
  if on_unregistered(on_done) then
    return
  end
  if row.kind == 'project' or row.kind == 'worktree' or row.kind == 'feature' then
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
  if row and (row.kind == 'project' or row.kind == 'worktree') and row.path then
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
  if on_unregistered() then
    return
  end
  local row = current_row()
  if not row or not row.path then
    message('Select a registered folder to remove.')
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

--- Feature 012 (FR-015): refuse, before any request, an action on an agent
--- that runs in the Herdr app. True when refused.
local function refuse_app(pane_id, action)
  if type(pane_id) == 'string' and pane_id:sub(1, 4) == 'app:' then
    message('Herdr-app agent: ' .. action .. ' needs the Herdr TUI') -- short: narrow panes (dogfooding)
    render()
    return true
  end
  return false
end

--- Focus an agent's pane in Herdr (FR-010). Also used by the inbox view's f.
function M.focus_pane(pane_id, on_done)
  if refuse_app(pane_id, 'focus') then
    return on_done and on_done(false)
  end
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
  if refuse_app(row.pane_id, 'focus') then
    return on_done and on_done(false)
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
local function gate(path, action)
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
    if app_observed() then
      say((action or 'This action') .. ' needs the Herdr TUI; agents in the Herdr app are shown read-only')
    else
      say('Feature workspaces need Herdr: ' .. herdr_line())
    end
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

--- Expand a checkout's row and, for a linked worktree, its project row, so
--- a row inside it can be focused (010 R6). main: the main checkout when
--- known.
local function expand_checkout(path, main)
  S.expanded['p:' .. path] = true
  local repo = S.repos[path]
  main = main or (type(repo) == 'table' and repo.main_checkout) or nil
  if main then
    S.expanded['p:' .. main] = true
  end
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
        expand_checkout(focus, repo.main_checkout)
        if typed then
          -- The cursor goes to the agent row, else the feature row (R6).
          S.expanded[fid] = true
          S.focus_alt = fid
          return after_action(out, 'g:' .. sl.pane_id, 'Started ' .. prep.name
            .. '. The next step is waiting in the agent\'s input · ' .. ui.hint_text({ { 'f', 'pane' } }), on_done)
        end
        return after_action(out, fid, 'Started ' .. prep.name .. copied, on_done)
      end
      local focus = st and st.registered and st.worktree
      if focus then
        expand_checkout(focus, repo.main_checkout)
      end
      after_action(out, focus and ('f:' .. focus .. '\0' .. prep.name) or nil, workspaces.describe(out) .. copied,
        on_done)
    end)
  end)
end

---------------------------------------------------------------------------
-- Registering unregistered worktrees (Feature 017, research R3)
---------------------------------------------------------------------------

--- Confirm, then register `paths` (worktrees of the project `main`) as one
--- `register` action. all: the D dialog (count and every path). Needs no
--- Herdr; refused while another action or an inbox answer runs (FR-014).
local function register_rows(main, paths, on_done, all)
  if S.acting and vim.uv.now() - S.acting < 120000 then
    say('Another action is still running; wait for its message.')
    return done_with(on_done)
  end
  if inbox.sending() then
    say('An inbox answer is being sent; wait for it.')
    return done_with(on_done)
  end
  local pname = safe(name_of(main))
  local lines, items
  if all then
    lines = { string.format('Register %d worktree%s of %s?', #paths, #paths == 1 and '' or 's', pname) }
    for _, p in ipairs(paths) do
      lines[#lines + 1] = '  ' .. safe(workspaces.home_short(p))
    end
    items = { 'Register all', 'Cancel' }
  else
    lines = { 'Register ' .. safe(workspaces.home_short(paths[1])) .. '?' }
    items = { 'Register', 'Cancel' }
  end
  confirm_select(lines, lines[1], items, function(choice)
    if choice ~= items[1] then
      local out = workspaces.refuse('register', main, nil, 'cancelled at the confirmation', 'cancelled')
      say('Registration cancelled; nothing was changed.')
      return done_with(on_done, out)
    end
    local session = S.session
    acting(function(k)
      workspaces.register_worktrees(main, paths, k)
    end, function(out)
      if S.session ~= session or not is_open() then
        return done_with(on_done, out)
      end
      if out.result == 'refused' then
        say('Registration refused: ' .. agents.sanitize(out.reason or '?'), vim.log.levels.WARN)
        return done_with(on_done, out)
      end
      local text
      if #out.failed == 0 then
        text = #out.registered == 1 and not all and ('Registered ' .. safe(workspaces.home_short(out.registered[1])) .. '.')
          or string.format('Registered %d worktree%s of %s.', #out.registered, #out.registered == 1 and '' or 's', pname)
      else
        local fails = {}
        for _, f in ipairs(out.failed) do
          fails[#fails + 1] = 'FAILED ' .. safe(f.error) -- whole: it names the path
        end
        text = string.format('Registered %d of %d worktrees; %s.', #out.registered, #paths, table.concat(fails, '; '))
      end
      S.expanded['p:' .. main] = true
      for _, p in ipairs(out.registered) do
        add_member(p)
      end
      say(text, #out.failed > 0 and vim.log.levels.WARN or nil)
      local pending = #out.registered + 1
      local function step()
        pending = pending - 1
        if pending == 0 then
          read_unregistered_all()
          done_with(on_done, out)
        end
      end
      for _, p in ipairs(out.registered) do
        refresh_one(p, step)
      end
      step()
    end)
  end)
end

--- a: on a dimmed row, register that worktree; elsewhere prompt for a
--- path as before (FR-004).
function M.register_key(on_done)
  local row = current_row()
  if row and row.kind == 'unregistered' then
    return register_rows(row.main, { row.path }, on_done, false)
  end
  M.prompt_register()
  done_with(on_done)
end

--- D: register every unregistered worktree of the project under the
--- cursor (a project row or one of its dimmed rows), after one
--- confirmation (FR-004, FR-005).
function M.register_all(on_done)
  local row = current_row()
  local main
  if row and row.kind == 'unregistered' then
    main = row.main
  elseif row and row.kind == 'project' then
    local repo = S.repos[row.path or row.repo_path]
    main = type(repo) == 'table' and not repo.error and repo.main_checkout or row.path
  end
  if not main then
    say('Put the cursor on a project or an unregistered worktree to register its worktrees.')
    return done_with(on_done)
  end
  local paths = {}
  for _, u in ipairs(S.unregistered[main] or {}) do
    if not S.members[u.path] then
      paths[#paths + 1] = u.path
    end
  end
  if #paths == 0 then
    say('No unregistered worktrees under ' .. safe(name_of(main)) .. '.')
    return done_with(on_done)
  end
  register_rows(main, paths, on_done, true)
end

--- n: start a new feature in the project under the cursor (FR-001).
function M.new_feature(on_done)
  local row = current_row()
  local path = row and (row.path or row.repo_path)
  if not path or (row.kind ~= 'project' and row.kind ~= 'worktree' and row.kind ~= 'feature'
      and row.kind ~= 'workspace') then
    say('Put the cursor on a project or a feature to start a new feature')
    return done_with(on_done)
  end
  if not gate(path, 'Starting a feature (n)') then
    return done_with(on_done)
  end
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
      expand_checkout(focus, S.repos[path] and S.repos[path].main_checkout)
    end
    after_action(out, nil, nil, on_done)
  end)
end

--- w: open the feature under the cursor in its workspace (FR-006).
function M.open_workspace(on_done)
  if on_unregistered(on_done) then
    return
  end
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to open it in a workspace')
    return done_with(on_done)
  end
  if not gate(row.path, 'Opening a workspace (w)') then
    return done_with(on_done)
  end
  open_feature(row.path, row.fid, on_done)
end

--- Feature 017 (research R4): A on a feature without a workspace: one
--- start_agent action opens the workspace and starts the agent in its
--- first pane.
local function run_open_agent(path, fid, cfg, opts, on_done)
  say('Opening ' .. fid .. ' and starting agent ' .. cfg.kind .. '…')
  acting(function(k)
    workspaces.start_agent(path, fid, k, opts)
  end, function(out)
    local focus = out.status and out.status.registered and out.status.worktree
    if focus then
      expand_checkout(focus, S.repos[path] and S.repos[path].main_checkout)
    end
    local text
    if out.result == 'ok' then
      local ctx = out.ctx or {}
      if ctx.reused == false then
        text = 'Opened ' .. fid .. ' and started agent ' .. cfg.kind .. ' in a new tab (first pane not empty: '
          .. (ctx.first_pane_reason or '?') .. ').'
      else
        text = 'Opened ' .. fid .. ' and started agent ' .. cfg.kind .. ' in its first pane.'
      end
    end
    after_action(out, nil, text, on_done)
  end)
end

--- Open `fid` of the project at `path` in its workspace, confirming what
--- would be created (FR-006). Used by w, and by n for an unfinished feature.
--- o.agent (Feature 017): A on a feature without a workspace; the same
--- dialog also names the agent, and one action opens and starts it.
function open_feature(path, fid, on_done, o)
  o = o or {}
  local cfg = o.agent
  workspaces.inspect(path, fid, vim.list_slice(S.order), function(info)
    if info.error then
      say('Cannot open ' .. fid .. ': ' .. agents.sanitize(info.error))
      return done_with(on_done)
    end
    local st, repo = info.status, info.repo
    if cfg and st.main then
      -- Refused and logged by the action, as w refuses it (nothing opens).
      return run_open_agent(path, fid, cfg, {}, on_done)
    end
    if not cfg and ((st.summary == 'complete' and not st.label_mismatch) or st.main) then
      return run_open(path, fid, {}, on_done)
    end
    local base = repo.base_default
    local function ask()
      local title = cfg and string.format('Open %s and start agent %s?', fid, cfg.kind)
        or string.format('Open %s in a workspace?', fid)
      local lines = { title }
      for _, p in ipairs(workspaces.open_plan(repo, st, { base = base })) do
        lines[#lines + 1] = '  ' .. p.text
      end
      if cfg then
        lines[#lines + 1] = '  Agent     ' .. cfg.kind .. ' in the first pane (nothing typed)'
      end
      local items
      if st.label_mismatch then
        lines[#lines + 1] = string.format('  Feature tag "%s" set by hand (does not match %s)', agents.sanitize(st.label_mismatch), fid)
        items = { 'Keep tag', 'Replace tag' }
      else
        items = { cfg and 'Open and start agent' or 'Open' }
      end
      if not st.branch then
        items[#items + 1] = 'Change base…'
      end
      items[#items + 1] = 'Cancel'
      local prompt = cfg and title or string.format('Open %s?', fid)
      confirm_select(lines, prompt, items, function(choice)
        if choice == nil or choice == 'Cancel' then
          if cfg then
            local out = workspaces.refuse('start_agent', repo.main_checkout, fid, 'cancelled at the confirmation',
              'cancelled')
            say('Start agent cancelled; nothing was opened.')
            return done_with(on_done, out)
          end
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
        if cfg then
          return run_open_agent(path, fid, cfg, { base = base, replace_label = choice == 'Replace tag' }, on_done)
        end
        run_open(path, fid, { base = base, replace_label = choice == 'Replace tag' }, on_done)
      end)
    end
    ask()
  end)
end

--- A: start the configured agent in the feature's workspace (FR-007).
function M.start_agent(on_done)
  if on_unregistered(on_done) then
    return
  end
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to start an agent')
    return done_with(on_done)
  end
  if not gate(row.path, 'Starting an agent (A)') then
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
    -- Feature 017 (FR-008): no workspace yet: open it and start the agent
    -- in its first pane, after one confirmation.
    if info.status and not info.status.workspace then
      return open_feature(row.path, fid, on_done, { agent = cfg })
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
        workspaces.start_agent(row.path, fid, k, { need_workspace = true })
      end, function(out)
        local text
        if out.result == 'ok' then
          local ctx = out.ctx or {}
          if out.action == 'start_agent' and ctx.reused then
            text = 'Started agent ' .. cfg.kind .. ' in the first pane of ' .. fid .. '.'
          else
            text = 'Started agent ' .. cfg.kind .. ' for ' .. fid .. ' in a new tab'
              .. (ctx.first_pane_reason and (' (first pane not empty: ' .. ctx.first_pane_reason .. ')') or '') .. '.'
          end
        end
        after_action(out, nil, text, on_done)
      end)
    end)
  end)
end

--- X: close the feature's workspace and remove its worktree (FR-008).
function M.close_workspace(on_done)
  if on_unregistered(on_done) then
    return
  end
  local row = feature_row()
  if not row then
    say('Put the cursor on a feature to close its workspace')
    return done_with(on_done)
  end
  if not gate(row.path, 'Closing a workspace (X)') then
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
  -- Review 1 S2: Herdr's snapshot cannot see an agent in the Herdr app,
  -- which may be working in this worktree; checked before and after the
  -- prompt, from the latest app read.
  local function app_busy()
    for _, v in ipairs(feature_agents(row.path, fid)) do
      if agents.is_app(v) and (v.state == 'working' or v.state == 'blocked') then
        return string.format('agent %s (pane %s) is %s in the Herdr app', v.name, agents.sanitize(v.pane_id), v.state)
      end
    end
  end
  acting(function(k)
    workspaces.close(row.path, fid, confirm, k, app_busy)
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

-- Feature 019 (R9, contracts/judge-sharing.md "Watches"): while the
-- dashboard is open, a watch on the judge/ folder renders the header again
-- (200 ms debounce), and every 3 s the holders named as "elsewhere" are
-- checked for liveness (a killed holder leaves its files, so no event).
local function stop_judge_watch()
  local w = S.judge_watch
  S.judge_watch = nil
  if not w then
    return
  end
  for _, h in ipairs({ w.event, w.debounce, w.alive }) do
    if h and not h:is_closing() then
      pcall(function()
        h:stop()
      end)
      h:close()
    end
  end
end
M._stop_judge_watch = stop_judge_watch

local function start_judge_watch()
  stop_judge_watch()
  local jl = require('specforge.judgelock')
  local dir = jl.dir()
  local w = { debounce = vim.uv.new_timer(), alive = vim.uv.new_timer() }
  S.judge_watch = w
  local session = S.session
  local function later()
    if S.judge_watch ~= w then
      return
    end
    w.debounce:stop()
    w.debounce:start(200, 0, vim.schedule_wrap(function()
      if S.judge_watch == w and S.session == session and is_open() then
        render()
      end
    end))
  end
  -- The folder is made by the first judge lock, never by the dashboard
  -- (opening writes nothing); until it exists the 3 s check looks for it.
  local function watch_dir()
    if w.event or not vim.uv.fs_stat(dir) then
      return false
    end
    w.event = vim.uv.new_fs_event()
    if w.event then
      pcall(function()
        w.event:start(dir, {}, function()
          later()
        end)
      end)
    end
    return true
  end
  watch_dir()
  -- Liveness of the holders named elsewhere: render only when it changed.
  w.alive:start(3000, 3000, vim.schedule_wrap(function()
    if S.judge_watch ~= w or not is_open() then
      return
    end
    local changed = watch_dir()
    for main, pid in pairs(S.judge_elsewhere or {}) do
      local h = jl.holder(main)
      if not h or h.pid ~= pid then
        changed = true
      end
    end
    if changed then
      render()
    end
  end))
end
M._start_judge_watch = start_judge_watch

-- Feature 019 (R8, FR-006–FR-009): the help page (`?`): a centred float
-- with the parts Quick start, Keys, Colours and Words. `]]` / `[[` jump
-- between parts; q, ? and Esc close it.
function M.open_help()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  local H = { rows = {} }
  local function geometry()
    local w = math.max(math.min(84, vim.o.columns - 4), 20)
    local h = math.max(math.floor(vim.o.lines * 0.9), 3)
    return w, h, math.max(math.floor((vim.o.lines - h) / 2) - 1, 0), math.max(math.floor((vim.o.columns - w) / 2), 0)
  end
  local w, h, row, col = geometry()
  local function fill(width)
    local lines, marks, rows = ui.help(width)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    ui.apply(buf, marks)
    H.rows = rows
  end
  fill(w)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    row = row,
    col = col,
    width = w,
    height = h,
    style = 'minimal',
    border = 'rounded',
    title = ' SpecForge help ',
    title_pos = 'center',
  })
  vim.wo[win].winhighlight = 'FloatBorder:SpecForgeHelpBorder,FloatTitle:SpecForgeHelpBorder'
  vim.wo[win].wrap = false
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  local function close()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  local function jump(dir)
    local cur = vim.api.nvim_win_get_cursor(win)[1]
    local target
    if dir > 0 then
      for _, r in ipairs(H.rows) do
        if r > cur then
          target = r
          break
        end
      end
    else
      for i = #H.rows, 1, -1 do
        if H.rows[i] < cur then
          target = H.rows[i]
          break
        end
      end
    end
    if target then
      vim.api.nvim_win_set_cursor(win, { target, 0 })
    end
  end
  local function map(lhs, fn)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  for _, k in ipairs({ 'q', '?', '<Esc>' }) do
    map(k, close)
  end
  map(']]', function() jump(1) end)
  map('[[', function() jump(-1) end)
  vim.api.nvim_create_autocmd('WinLeave', { buffer = buf, once = true, callback = close })
  -- Resized with the editor: drawn again at the new width.
  local group = vim.api.nvim_create_augroup('SpecForgeHelp' .. buf, { clear = true })
  vim.api.nvim_create_autocmd('VimResized', {
    group = group,
    callback = function()
      if not vim.api.nvim_win_is_valid(win) then
        return pcall(vim.api.nvim_del_augroup_by_id, group)
      end
      local nw, nh, nr, nc = geometry()
      vim.api.nvim_win_set_config(win, { relative = 'editor', row = nr, col = nc, width = nw, height = nh })
      fill(nw)
    end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      pcall(vim.api.nvim_del_augroup_by_id, group)
    end,
  })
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
  map('a', function() M.register_key() end, 'Register checkout (on a dimmed worktree: register it)')
  map('D', function() M.register_all() end, 'Register all unregistered worktrees of the project')
  map('d', M.prompt_discover, 'Discover projects')
  -- Feature 016 (FR-006): r re-reads the registry, every checkout and Herdr,
  -- with no cool-down.
  map('r', function()
    registry.rewatch()
    refresh_all('full')
  end, 'Refresh the registry, projects and Herdr')
  map('x', M.remove_selected, 'Remove project from registry')
  map('v', function() require('specforge.vocabulary').open() end, 'Open vocabulary list')
  map('i', function() M.open_inbox() end, 'Open the inbox')
  map('L', function() M.open_audit() end, 'Open the audit trail')
  map('R', function() require('specforge.rules').open_view(dashboard_win()) end, 'Open the reply rules')
  map('U', function() require('specforge.usage').open() end, 'Open SpecForge model usage')
  map('?', function() M.open_help() end, 'Show help: quick start, keys, colours')
  map('q', M.close, 'Close dashboard')
  -- Feature 016 (research R3): shown again refreshes, after the window
  -- change settles.
  local shown = vim.api.nvim_create_augroup('SpecForgeDashboardShown', { clear = true })
  local function later()
    vim.schedule(shown_again)
  end
  vim.api.nvim_create_autocmd('FocusGained', { group = shown, callback = later })
  vim.api.nvim_create_autocmd('TabEnter', { group = shown, callback = later })
  vim.api.nvim_create_autocmd('BufEnter', { group = shown, buffer = buf, callback = later })
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      pcall(vim.api.nvim_del_augroup_by_id, shown)
      if S.registry_watch then
        registry.unwatch(S.registry_watch)
        S.registry_watch = nil
      end
      S.refresh_running, S.refresh_again, S.refresh_waiters = nil, nil, {}
      S.session = S.session + 1 -- invalidate in-flight work
      stop_app_poll()
      stop_judge_watch()
      local usage = package.loaded['specforge.usage']
      if usage then
        usage.on_change = nil
      end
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
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0', statuscolumn = '',
    wrap = false }) do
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
  ui.on_resize(S.buf, render) -- Feature 019 (R6)
  start_judge_watch()
  -- Feature 013 (US3-3): redraw the header when a usage record is written.
  require('specforge.usage').on_change = function()
    if is_open() then
      render()
    end
  end
  reload_membership()
  -- Feature 016: follow registry changes from any Neovim while open; the
  -- opening counts as a full refresh for the shown-again cool-down.
  S.refresh_running, S.refresh_again, S.refresh_waiters = nil, nil, {}
  S.last_full = vim.uv.now()
  if not S.registry_watch then
    S.registry_watch = registry.watch(function()
      if is_open() then
        refresh_all('registry')
      end
    end)
  end
  -- Feature 012 (R4): start on the checkout of Neovim's working folder.
  S.open_cwd = workspaces.canonical(vim.fn.getcwd())
  local here = cwd_checkout()
  if here then
    S.focus_id, S.focus_alt, S.cwd_expand = 'p:' .. here, nil, true
  end
  S.layout = layout.load()
  S.unregistered, S.unreg_scheduled = {}, false
  S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
  -- Feature 007 (R5): one connection at a time.
  require('specforge.watch').stop()
  herdr.start(on_herdr_change(S.session))
  start_app_poll(S.session)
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
  S.open_cwd, S.cwd_expand = nil, nil
  stop_app_poll()
  stop_judge_watch()
  S.pending, S.acting = nil, false
  S.unregistered, S.unreg_scheduled = {}, false
  S.unreg_token = S.unreg_token + 1
  S.refreshes = 0
  S.layout = {}
  if S.registry_watch then
    registry.unwatch(S.registry_watch)
    S.registry_watch = nil
  end
  S.refresh_running, S.refresh_again, S.refresh_waiters, S.last_full = nil, nil, {}, nil
end

M._current_row = current_row

-- Feature 006: redraw on inbox changes; the inbox view shows the Herdr line.
inbox.on_change('dashboard', function()
  if is_open() then
    render()
  end
end)
inbox.herdr_state = function()
  return herdr_live(), herdr_line(), app_observed()
end
-- Feature 019 (T034): a shared item says where the judge runs.
inbox.judge_where = function(main)
  local w = judge_where(main)
  if w == 'here' then
    return 'here'
  elseif w == 'not_started' then
    return 'in another SpecForge'
  end
  return where_text(w)
end

return M
