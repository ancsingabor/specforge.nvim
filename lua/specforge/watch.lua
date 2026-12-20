-- The background watcher (Feature 007, research R5; contracts/herdr.md,
-- "Who holds the connection"). While Neovim runs and the dashboard is
-- closed, it holds the one Herdr connection and feeds the inbox, so agents
-- that start waiting (or block) are listed when the dashboard opens, with
-- their waiting time counted from first sight. The dashboard stops it when
-- it opens and starts it again when it closes. Turned off with
-- vim.g.specforge = { watch = false }; it never runs without a registered
-- project. It reads what the dashboard reads (the registry, Feature 001
-- observations and Git worktrees, every 60 s) and places agents with the
-- same Feature 004 call sequence. When Herdr is unavailable it shows and
-- decides nothing; 004's reconnect timer keeps trying. Feature 016: it
-- also re-reads the registry when the folder changes (registry.watch), so
-- a checkout registered or removed in another Neovim is judged, or no
-- longer judged, here too.
local uv = vim.uv
local registry = require('specforge.registry')
local observer = require('specforge.observer')
local workspaces = require('specforge.workspaces')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local inbox = require('specforge.inbox')

local M = {}

M.REFRESH_MS = 60000

local W = {
  running = false,
  gen = 0, -- bumped by start and stop; late callbacks compare it
  order = {}, -- registered checkout paths
  obs = {}, -- path -> Feature 001 observation
  repos = {}, -- path -> workspaces.read_repo result
  seen = {}, -- pane_id -> last agent view (ended tracking)
  snapshot = nil, -- the last snapshot confirmed while live
  build = 0,
  timer = nil,
  registry_watch = nil, -- Feature 016: the registry.watch subscription
}
M._state = W

--- Whether watching is wanted: not turned off, and a project registered.
function M.enabled()
  local g = vim.g.specforge
  if type(g) == 'table' and g.watch == false then
    return false
  end
  return #(registry.list()) > 0
end

function M.running()
  return W.running
end

--- Place the agents of a snapshot and feed the inbox (the call sequence of
--- the dashboard's rebuild_agents and _feed_inbox).
local function feed(snapshot)
  W.build = W.build + 1
  local token, gen = W.build, W.gen
  agents.build(snapshot, vim.list_slice(W.order), W.obs, vim.env.HERDR_PANE_ID, W.seen, function(result)
    if W.gen ~= gen or W.build ~= token or not W.running then
      return
    end
    W.seen = result.seen
    local views, placement = {}, {}
    local function main_of(path)
      local repo = W.repos[path]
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
    inbox.update(views, placement, { background = true })
  end)
end

--- Read the observations of every registered checkout, and their Git
--- worktrees while Herdr is live (as the dashboard: without Herdr nothing
--- runs a process, 001 FR-008), then place the agents again.
local function read_all()
  local gen = W.gen
  local paths = vim.list_slice(W.order)
  local git = herdr.status() == 'live'
  local pending = (git and 2 or 1) * #paths + 1
  local function step()
    pending = pending - 1
    if pending == 0 and W.gen == gen and W.snapshot then
      feed(W.snapshot)
    end
  end
  for _, path in ipairs(paths) do
    observer.read_project(path, function(result)
      vim.schedule(function()
        if W.gen == gen and result.ok then
          W.obs[path] = result
        end
        step()
      end)
    end)
    if git then
      workspaces.read_repo(path, function(repo)
        vim.schedule(function()
          if W.gen == gen and not repo.error then
            W.repos[path] = repo
          end
          step()
        end)
      end, paths)
    end
  end
  step()
end

--- Feature 016: the registry folder changed. Rebuild the view, drop what
--- removed checkouts left, and read again (which feeds the inbox).
local function on_registry_change()
  if not W.running then
    return
  end
  local order, now = {}, {}
  for _, e in ipairs((registry.list())) do
    order[#order + 1] = e.path
    now[e.path] = true
  end
  table.sort(order)
  for _, path in ipairs(W.order) do
    if not now[path] then
      W.obs[path], W.repos[path] = nil, nil
    end
  end
  W.order = order
  read_all()
end

local function stop_timer()
  if W.timer then
    if not W.timer:is_closing() then
      W.timer:stop()
      W.timer:close()
    end
    W.timer = nil
  end
end

--- Start watching, unless turned off, already running, or the dashboard
--- (which holds the connection then) is open.
function M.start()
  if W.running or not M.enabled() then
    return
  end
  local okd, dashboard = pcall(require, 'specforge.dashboard')
  if okd and dashboard.is_open() then
    return
  end
  W.running = true
  W.gen = W.gen + 1
  local gen = W.gen
  W.order, W.obs, W.repos, W.seen, W.snapshot = {}, {}, {}, {}, nil
  for _, e in ipairs((registry.list())) do
    W.order[#W.order + 1] = e.path
  end
  table.sort(W.order)
  read_all()
  W.registry_watch = registry.watch(on_registry_change)
  herdr.start(function(state)
    if W.gen ~= gen or not W.running then
      return
    end
    if state.status == 'live' and state.snapshot then
      local was_live = W.snapshot ~= nil
      W.snapshot = state.snapshot
      if was_live then
        feed(state.snapshot)
      else
        read_all() -- reads the worktrees now that Herdr is live, then feeds
      end
    else
      -- Unavailable: show and decide nothing (items are hidden while
      -- Herdr is not live, and no new item is made).
      W.snapshot = nil
    end
  end)
  W.timer = uv.new_timer()
  W.timer:start(M.REFRESH_MS, M.REFRESH_MS, function()
    vim.schedule(function()
      if W.gen == gen and W.running then
        read_all()
      end
    end)
  end)
end

--- Stop watching: the timer and the Herdr connection. The inbox keeps its
--- state (the dashboard takes over).
function M.stop()
  if not W.running then
    return
  end
  W.running = false
  W.gen = W.gen + 1
  stop_timer()
  registry.unwatch(W.registry_watch)
  W.registry_watch = nil
  herdr.stop()
  inbox.handover()
end

return M
