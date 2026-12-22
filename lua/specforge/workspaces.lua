-- Feature workspaces (Feature 005): one feature = one branch, one worktree,
-- one Herdr workspace and one specforge_feature label.
--
-- Herdr does every write to Git and Herdr (worktree.create/open/remove),
-- through herdr.act() and only inside an action the developer confirmed.
-- SpecForge itself runs git only to read. Nothing about a feature in
-- progress is stored: each action re-reads Git and a fresh snapshot, then
-- runs only the missing steps (research R9). Each action appends one line
-- to stdpath('state')/specforge/actions.jsonl (R10). The only file written
-- in a repository is the git-ignored .specify/feature.json of a new
-- worktree (R4).
-- Feature 010: the dashboard's read also parses each worktree's HEAD,
-- `detached` and `prunable` lines, and, for a registered linked worktree,
-- reads `repo.self`, the features its branch changed (research R3, FR-004),
-- with three more read-only calls (merge-base, diff --name-only, ls-files).
local uv = vim.uv
local observer = require('specforge.observer')
local registry = require('specforge.registry')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')

local M = {}

M.MAX_SHORT = 40
M.TOKEN = 'specforge_feature'
M.SOURCE = 'specforge'
M.AGENT_TIMEOUT_MS = 10000
-- A new pane's shell may still be loading its configuration. Herdr then
-- refuses agent.start with agent_pane_busy (nothing started), so SpecForge
-- waits and tries again, for at most AGENT_READY_MS.
M.AGENT_READY_MS = 15000
M.AGENT_RETRY_MS = 300
-- Feature 017: names tried for one agent (<kind>-<number>, then -2, -3, …).
-- Review 1 L3: high enough that a feature never runs out in practice.
M.AGENT_NAME_TRIES = 99
M.PARTS = { 'branch', 'worktree', 'workspace', 'label', 'registered' }

-- What the developer reads for a part (008 dogfooding): SpecForge's hidden
-- workspace token is the "feature tag", so "label" stays Herdr's own name.
local PART_TEXT = { label = 'feature tag' }
function M.part_text(parts)
  local out = {}
  for i, p in ipairs(parts) do
    out[i] = PART_TEXT[p] or p
  end
  return table.concat(out, ', ')
end

---------------------------------------------------------------------------
-- Names (data model: Feature name)
---------------------------------------------------------------------------

local function trim_dashes(s)
  return (s:gsub('^%-+', ''):gsub('%-+$', ''))
end

--- Clean typed text into a short name, or nil when nothing is left.
function M.clean_name(s)
  if type(s) ~= 'string' then
    return nil
  end
  s = trim_dashes(s:lower():gsub('[^a-z0-9]+', '-'))
  s = trim_dashes(s:sub(1, M.MAX_SHORT))
  return s ~= '' and s or nil
end

--- ^[a-z0-9]+(-[a-z0-9]+)*$ and 1–40 characters.
function M.valid_short(s)
  return type(s) == 'string' and #s >= 1 and #s <= M.MAX_SHORT and s:match('^[a-z0-9%-]+$') ~= nil
    and s:sub(1, 1) ~= '-' and s:sub(-1) ~= '-' and not s:find('--', 1, true)
end

--- A full feature name: <number>-<short>, usable as branch, folder, label.
function M.valid_name(s)
  if type(s) ~= 'string' or not observer.is_feature_dir_name(s) then
    return false
  end
  local short = s:match('^%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-(.+)$') or s:match('^%d%d%d+%-(.+)$')
  return short ~= nil and M.valid_short(short)
end

---------------------------------------------------------------------------
-- Async helpers: coroutines over vim.system and herdr callbacks
---------------------------------------------------------------------------

--- Run fn in a coroutine; cb(result) on the main loop. Errors become
--- { error = 'Internal error: …' }.
local function spawn(fn, cb)
  local co = coroutine.create(function()
    local ok, res = pcall(fn)
    if not ok then
      res = { error = 'Internal error: ' .. tostring(res) }
    end
    vim.schedule(function()
      cb(res)
    end)
  end)
  local ok, err = coroutine.resume(co)
  if not ok then
    error(err)
  end
end
M._spawn = spawn

--- Inside a coroutine: start(k) begins async work that calls k(...) once.
--- Returns k's arguments, resumed on the main loop.
local function await(start)
  local co = coroutine.running()
  assert(co, 'await must run inside a coroutine')
  local out, done, yielded
  start(function(...)
    out = { n = select('#', ...), ... }
    done = true
    if yielded then
      vim.schedule(function()
        local ok, err = coroutine.resume(co)
        if not ok then
          error(err)
        end
      end)
    end
  end)
  if not done then
    yielded = true
    coroutine.yield()
  end
  return unpack(out, 1, out.n)
end

M._git_calls = {} -- argument lists of every git call (tests, W10)

--- Read-only git in `dir`. Returns code, stdout (trimmed), stderr.
--- Leading `'-c', '<key>=<value>'` pairs are extra configuration; the
--- recorded call (M._git_calls) starts at the subcommand.
local function git(dir, ...)
  local args = { 'git', '-c', 'core.fsmonitor=false', '-C', dir, ... }
  local rec = { ... }
  while rec[1] == '-c' do
    table.remove(rec, 1)
    table.remove(rec, 1)
  end
  M._git_calls[#M._git_calls + 1] = rec
  local res = await(function(k)
    local ok = pcall(vim.system, args, { text = true, timeout = 5000, env = { GIT_OPTIONAL_LOCKS = '0' } }, k)
    if not ok then
      k({ code = -1, stdout = '', stderr = 'git could not be run' })
    end
  end)
  -- Trim only the end: `git status --porcelain` lines start with a space (" M path").
  return res.code, ((res.stdout or ''):gsub('%s+$', '')), vim.trim(res.stderr or '')
end

local function act(token, method, params)
  return await(function(k)
    herdr.act(method, params, token, k)
  end)
end

---------------------------------------------------------------------------
-- Paths
---------------------------------------------------------------------------

--- Canonical form of a path that may not exist yet: the nearest existing
--- ancestor resolved, the rest appended.
function M.canonical(path)
  if type(path) ~= 'string' or path:sub(1, 1) ~= '/' then
    return nil
  end
  path = vim.fs.normalize(path)
  local real = uv.fs_realpath(path)
  if real then
    return real
  end
  local parent, rest = vim.fs.dirname(path), vim.fs.basename(path)
  if parent == path then
    return path
  end
  local p = M.canonical(parent)
  return p and observer.join(p, rest) or nil
end

local function same_path(a, b)
  return a and b and (M.canonical(a) or a) == (M.canonical(b) or b)
end

local function home_short(path)
  local home = uv.os_homedir()
  if home and home ~= '' and path:sub(1, #home + 1) == home .. '/' then
    return '~' .. path:sub(#home + 1)
  end
  return path
end
M.home_short = home_short

---------------------------------------------------------------------------
-- Reading a repository (data model: Repository)
---------------------------------------------------------------------------

--- `git worktree list --porcelain`. Feature 010 (data model) also reads
--- HEAD (the commit), `detached`, and `prunable` (Git still records a
--- worktree whose folder is gone, research R4). M.canonical keeps the
--- recorded path of a folder that no longer exists.
local function parse_worktrees(out)
  local list, cur = {}, nil
  for line in (out .. '\n'):gmatch('([^\n]*)\n') do
    local p = line:match('^worktree (.+)$')
    if p then
      cur = { path = M.canonical(p) or p }
      list[#list + 1] = cur
    elseif cur then
      local b = line:match('^branch refs/heads/(.+)$')
      local head = line:match('^HEAD (%x+)$')
      if b then
        cur.branch = b
      elseif head then
        cur.head = head
      elseif line == 'bare' then
        cur.bare = true
      elseif line == 'detached' then
        cur.detached = true
      elseif line:match('^prunable') then
        cur.prunable = true
      end
    end
  end
  return list
end
M._parse_worktrees = parse_worktrees

--- Feature 010 (research R3): the feature ids of repository-relative paths
--- `specs/<id>/…`, sorted and without duplicates. Other paths are ignored.
function M.changed_features(paths)
  local seen, out = {}, {}
  for _, p in ipairs(paths or {}) do
    local id = type(p) == 'string' and p:match('^specs/([^/]+)/.') or nil
    if id and not seen[id] and observer.is_feature_dir_name(id) then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  table.sort(out)
  return out
end

--- Inside a coroutine: the features a registered linked worktree's branch
--- changed since its fork point from the main checkout's branch (or HEAD
--- when detached), committed, uncommitted or untracked (research R3).
--- Read-only: merge-base, diff --numstat, ls-files. The diff runs with
--- diff.autoRefreshIndex=false, so a stat-dirty file never makes Git write
--- the worktree's index (Review 1 B1); --numstat compares contents, so such
--- a file is not listed. core.quotePath=false keeps non-ASCII paths
--- unquoted (L1). The base is a full ref, never a same-named tag (L4).
local function read_self(checkout, repo)
  local main = repo.worktrees[1]
  local base = main.branch and ('refs/heads/' .. main.branch) or main.head
  if not base then
    return { changed_error = 'main checkout has no branch or commit' }
  end
  local function first_line(s)
    return (s or ''):match('^[^\n]*')
  end
  local code, mb, err = git(checkout, 'merge-base', 'HEAD', base)
  if code ~= 0 or mb == '' then
    return { changed_error = first_line(err) ~= '' and first_line(err) or 'git merge-base failed' }
  end
  local dcode, dout, derr = git(checkout, '-c', 'diff.autoRefreshIndex=false', '-c', 'core.quotePath=false', 'diff',
    '--numstat', '--no-renames', mb, '--', 'specs/')
  if dcode ~= 0 then
    return { changed_error = first_line(derr) ~= '' and first_line(derr) or 'git diff failed' }
  end
  local lcode, lout, lerr = git(checkout, '-c', 'core.quotePath=false', 'ls-files', '--others', '--exclude-standard', '--',
    'specs/')
  if lcode ~= 0 then
    return { changed_error = first_line(lerr) ~= '' and first_line(lerr) or 'git ls-files failed' }
  end
  local paths = {}
  for l in dout:gmatch('[^\n]+') do
    paths[#paths + 1] = l:match('^[^\t]*\t[^\t]*\t(.+)$') -- added, deleted, path
  end
  for l in lout:gmatch('[^\n]+') do
    paths[#paths + 1] = l
  end
  return { changed = M.changed_features(paths) }
end

local function read_json_file(path, max)
  local st = uv.fs_stat(path)
  if not st or st.type ~= 'file' or st.size > (max or 65536) then
    return nil
  end
  local fd = uv.fs_open(path, bit.bor(uv.constants.O_RDONLY, uv.constants.O_NONBLOCK or 0), 0)
  if not fd then
    return nil
  end
  local fst = uv.fs_fstat(fd)
  local data = fst and fst.type == 'file' and uv.fs_read(fd, max or 65536, 0) or nil
  uv.fs_close(fd)
  local ok, obj = pcall(vim.json.decode, data or '')
  return ok and type(obj) == 'table' and obj or nil
end

--- Inside a coroutine: the Spec Kit current feature of a checkout
--- (specs/<id>), read only inside the checkout's boundary.
local function read_current(checkout)
  local real = observer._resolve_within(checkout, observer.join(checkout, '.specify/feature.json'))
  -- observer resumes in libuv's fast context; come back to the main loop.
  await(function(k)
    vim.schedule(k)
  end)
  if not real then
    return nil
  end
  local obj = read_json_file(real)
  if not obj or type(obj.feature_directory) ~= 'string' then
    return nil
  end
  -- Review 1 L2: a trailing slash (specs/<id>/) names the same folder.
  local dir = obj.feature_directory:gsub('^%./', ''):gsub('/+$', '')
  if dir:sub(1, #checkout + 1) == checkout .. '/' then
    dir = dir:sub(#checkout + 2)
  end
  return dir
end

--- Inside a coroutine: read one repository from any of its checkouts.
--- registered: set of registered canonical paths (feature.json is read only
--- in those).
--- with_self (Feature 010): also read `repo.self` when `checkout` is a
--- registered linked worktree (the dashboard's read only; actions skip it).
local function read_repo_co(checkout, registered, with_self)
  local code, common = git(checkout, 'rev-parse', '--path-format=absolute', '--git-common-dir')
  if code ~= 0 or common == '' then
    return { error = 'Not a Git repository' }
  end
  local repo = { common_dir = M.canonical(common) or common }
  local wcode, wout = git(checkout, 'worktree', 'list', '--porcelain')
  if wcode ~= 0 then
    return { error = 'Cannot list worktrees' }
  end
  repo.worktrees = parse_worktrees(wout)
  if #repo.worktrees == 0 or repo.worktrees[1].bare then
    return { error = 'Not a supported Git repository (bare or no worktrees)' }
  end
  repo.main_checkout = repo.worktrees[1].path
  local _, bout = git(checkout, 'for-each-ref', '--format=%(refname:short)', 'refs/heads')
  repo.branches, repo.branch_set = {}, {}
  for b in bout:gmatch('[^\n]+') do
    repo.branches[#repo.branches + 1] = b
    repo.branch_set[b] = true
  end
  -- R7: origin/HEAD as recorded locally, else main, else master, else the
  -- main checkout's current branch. Never a fetch.
  local ocode, oref = git(checkout, 'symbolic-ref', '-q', 'refs/remotes/origin/HEAD')
  local origin = ocode == 0 and oref:match('^refs/remotes/origin/(.+)$') or nil
  if origin and repo.branch_set[origin] then
    repo.base_default = origin
  elseif repo.branch_set.main then
    repo.base_default = 'main'
  elseif repo.branch_set.master then
    repo.base_default = 'master'
  else
    repo.base_default = repo.worktrees[1].branch
  end
  local opts = read_json_file(observer.join(repo.main_checkout, '.specify/init-options.json')) or {}
  local numbering = opts.feature_numbering or opts.branch_numbering
  repo.numbering = numbering == 'timestamp' and 'timestamp' or 'sequential'
  for _, w in ipairs(repo.worktrees) do
    if registered and registered[w.path] then
      w.current = read_current(w.path)
    end
  end
  if with_self and registered and registered[checkout] and checkout ~= repo.main_checkout then
    for i = 2, #repo.worktrees do
      if repo.worktrees[i].path == checkout then
        repo.self = read_self(checkout, repo)
        break
      end
    end
  end
  return repo
end

--- Registered canonical checkout paths (Feature 001 registry).
local function registry_paths()
  local out = {}
  for _, e in ipairs((registry.list())) do
    out[#out + 1] = e.path
  end
  return out
end
M._registry_paths = registry_paths

local function set_of(list)
  local set = {}
  for _, p in ipairs(list or {}) do
    set[p] = true
  end
  return set
end

--- Read a repository (async). checkouts: registered canonical paths.
--- cb(repo | {error}).
function M.read_repo(checkout, cb, checkouts)
  spawn(function()
    return read_repo_co(checkout, set_of(checkouts), true)
  end, cb)
end

---------------------------------------------------------------------------
-- Unregistered worktrees (Feature 017, research R1, R2)
---------------------------------------------------------------------------

--- The own features of a worktree entry `w` of repo.worktrees: its branch
--- when that is a feature folder name, and the id of its Spec Kit current
--- feature (`specs/<id>`) when that is one. Sorted, distinct. Pure.
function M.own_features(w)
  local seen, out = {}, {}
  local function add(id)
    if type(id) == 'string' and not seen[id] and observer.is_feature_dir_name(id) then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  if type(w) == 'table' then
    add(w.branch)
    add(type(w.current) == 'string' and w.current:match('^specs/([^/]+)$') or nil)
  end
  table.sort(out)
  return out
end

--- The linked worktrees of `repo` (a read_repo result) that are not
--- registered (`members`: canonical path -> true), exist, are a Spec Kit
--- layout and have at least one own feature (async). Reads only `.specify`
--- (observer's boundary-checked listing) and `.specify/feature.json`
--- (64 KiB, inside the worktree) of each candidate; runs no Git (FR-002,
--- FR-003). cb(list of { path, branch, current, own, main }), sorted by path.
function M.read_unregistered(repo, members, cb)
  spawn(function()
    local out = {}
    if type(repo) ~= 'table' or repo.error then
      return out
    end
    for i = 2, #(repo.worktrees or {}) do
      local w = repo.worktrees[i]
      local st = not members[w.path] and not w.bare and not w.prunable and uv.fs_stat(w.path)
      if st and st.type == 'directory' then
        local res = await(function(k)
          observer.check_project(w.path, function(r)
            vim.schedule(function()
              k(r)
            end)
          end)
        end)
        if res.ok and res.path == w.path then
          local e = { path = w.path, branch = w.branch, current = read_current(w.path), main = repo.main_checkout }
          e.own = M.own_features(e)
          if #e.own > 0 then
            out[#out + 1] = e
          end
        end
      end
    end
    table.sort(out, function(a, b)
      return a.path < b.path
    end)
    return out
  end, cb)
end

---------------------------------------------------------------------------
-- Numbering and name checks (R5)
---------------------------------------------------------------------------

local function is_timestamp_name(s)
  return s:match('^%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-') ~= nil
end

--- Spec folder names of the registered checkouts of `repo`.
local function spec_names(repo, checkouts)
  local in_repo = {}
  for _, w in ipairs(repo.worktrees or {}) do
    in_repo[w.path] = true
  end
  local names = {}
  for _, c in ipairs(checkouts or {}) do
    if in_repo[c] then
      local req = uv.fs_scandir(observer.join(c, 'specs'))
      while req do
        local name, typ = uv.fs_scandir_next(req)
        if not name then
          break
        end
        if typ == 'directory' or typ == 'link' then
          names[#names + 1] = name
        end
      end
    end
  end
  return names
end

local function used_names(repo, checkouts)
  local out = {}
  for _, b in ipairs(repo.branches or {}) do
    out[#out + 1] = { name = b, where = 'branch' }
  end
  for _, w in ipairs(repo.worktrees or {}) do
    if w.branch then
      out[#out + 1] = { name = w.branch, where = 'worktree ' .. w.path }
    end
  end
  for _, s in ipairs(spec_names(repo, checkouts)) do
    out[#out + 1] = { name = s, where = 'spec folder specs/' .. s }
  end
  return out
end

--- The next feature name for `short`. checkouts: registered paths.
function M.next_name(repo, short, checkouts, now)
  if repo.numbering == 'timestamp' then
    return os.date('%Y%m%d-%H%M%S', now or os.time()) .. '-' .. short
  end
  local high = 0
  for _, u in ipairs(used_names(repo, checkouts)) do
    local n = not is_timestamp_name(u.name) and u.name:match('^(%d%d%d+)%-')
    if n and tonumber(n) > high then
      high = tonumber(n)
    end
  end
  return string.format('%03d', high + 1) .. '-' .. short
end

local function number_of(name)
  return name:match('^(%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d)%-') or name:match('^(%d%d%d+)%-')
end

--- Nil when free, else what uses the name or its number.
function M.name_in_use(repo, name, checkouts)
  local num = number_of(name)
  for _, u in ipairs(used_names(repo, checkouts)) do
    if u.name == name then
      return name .. ' is already used by ' .. u.where
    end
    if num and (number_of(u.name) == num or u.name == num) then
      return 'number ' .. num .. ' is already used by ' .. u.where .. ' (' .. agents.sanitize(u.name) .. ')'
    end
  end
  return nil
end

--- R6: the default worktree folder for a feature.
function M.default_folder(repo, name)
  local main = repo.main_checkout
  local cfg = type(vim.g.specforge) == 'table' and vim.g.specforge.worktree_dir or nil
  local path
  if type(cfg) == 'string' and cfg ~= '' then
    path = vim.fs.normalize(cfg) .. '/' .. vim.fs.basename(main) .. '/' .. name
  else
    path = vim.fs.dirname(main) .. '/' .. vim.fs.basename(main) .. '.worktrees/' .. name
  end
  return M.canonical(path) or path
end

--- True, or nil and the reason the folder cannot hold a new worktree.
--- opts.exists_ok: the worktree already exists there (register check only).
function M.folder_ok(path, checkouts, opts)
  opts = opts or {}
  if type(path) ~= 'string' or path:sub(1, 1) ~= '/' then
    return nil, 'worktree folder is not an absolute path'
  end
  if not opts.exists_ok and uv.fs_lstat(path) then
    return nil, 'folder already exists: ' .. path
  end
  for _, c in ipairs(checkouts or {}) do
    if c ~= path and observer.contains(c, path) then
      return nil, 'worktree is inside another checkout (' .. c .. ')'
    end
  end
  if opts.exists_ok then
    return true
  end
  local parent = vim.fs.dirname(path)
  while parent ~= '/' and not uv.fs_stat(parent) do
    parent = vim.fs.dirname(parent)
  end
  if not uv.fs_access(parent, 'W') then
    return nil, 'folder ' .. parent .. ' is not writable'
  end
  return true
end

---------------------------------------------------------------------------
-- Agent configuration (R3)
---------------------------------------------------------------------------

local function validate_agent(a)
  if type(a) ~= 'table' then
    return nil, 'agent configuration must be a table { kind = …, args = { … } }'
  end
  if type(a.kind) ~= 'string' or not a.kind:match('^[A-Za-z0-9_.-]+$') or #a.kind > 64 then
    return nil, 'agent kind must be 1–64 characters of letters, digits, _ . -'
  end
  local args = a.args == nil and {} or a.args
  if type(args) ~= 'table' or (next(args) ~= nil and not vim.islist(args)) or #args > 32 then
    return nil, 'agent args must be a list of at most 32 strings'
  end
  for _, x in ipairs(args) do
    if type(x) ~= 'string' or #x > 256 then
      return nil, 'agent args must be strings of at most 256 characters'
    end
  end
  local line = a.start_line
  if line ~= nil and (type(line) ~= 'string' or #line > 256 or line:find('%c')) then
    return nil, 'agent start_line must be one line of at most 256 characters'
  end
  return { kind = a.kind, args = vim.list_slice(args), start_line = line }
end

--- project_agents[main_checkout], else agent, else nil. Returns config, or
--- nil and a reason when one is set but invalid.
--- A configuration is { kind, args, start_line }. start_line (Feature 008,
--- optional) is the text typed, not submitted, into an agent started with
--- n -> "Start with agent": one line of at most 256 characters, where
--- {name} becomes the feature name. '' turns typing off. When absent, the
--- agent kind's preset default is used (the claude preset ships
--- '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/{name} ').
function M.agent_config(main_checkout)
  local g = type(vim.g.specforge) == 'table' and vim.g.specforge or {}
  local per
  if type(g.project_agents) == 'table' then
    -- Keys may be written as ~/… or through a symlink (Review 1 N6).
    for k, v in pairs(g.project_agents) do
      if type(k) == 'string' and M.canonical(vim.fs.normalize(k)) == M.canonical(main_checkout) then
        per = v
        break
      end
    end
  end
  local a = per or g.agent
  if a == nil then
    return nil
  end
  return validate_agent(a)
end

---------------------------------------------------------------------------
-- Status (data model: Feature workspace)
---------------------------------------------------------------------------

local function token_of(t)
  local v = type(t) == 'table' and t[M.TOKEN] or nil
  return type(v) == 'string' and v ~= '' and v or nil
end

--- The workspace and parts of one feature. checkouts: registered paths.
function M.status(repo, name, snapshot, checkouts)
  local st = { name = name, missing = {} }
  st.branch = repo.branch_set and repo.branch_set[name] or false
  for _, w in ipairs(repo.worktrees or {}) do
    if w.branch == name then
      st.worktree, st.current = w.path, w.current
      st.main = w.path == repo.main_checkout
      break
    end
  end
  if st.worktree and snapshot then
    for _, ws in ipairs(snapshot.workspaces or {}) do
      local cp = type(ws.worktree) == 'table' and ws.worktree.checkout_path or nil
      if type(cp) == 'string' and same_path(cp, st.worktree) then
        st.workspace = ws
        break
      end
    end
  end
  local token = st.workspace and token_of(st.workspace.tokens)
  st.label = token == name
  if token and token ~= name then
    st.label_mismatch = token
  end
  st.registered = st.worktree ~= nil and set_of(checkouts)[st.worktree] == true
  -- The main checkout's workspace is Herdr's repo parent: SpecForge never
  -- labels it (FR-010), so no label is expected there.
  local present = {
    branch = st.branch, worktree = st.worktree ~= nil, workspace = st.workspace ~= nil,
    label = st.label or st.label_mismatch ~= nil or (st.main and st.workspace ~= nil), registered = st.registered,
  }
  local any = false
  for _, part in ipairs(M.PARTS) do
    if present[part] then
      any = true
    else
      st.missing[#st.missing + 1] = part
    end
  end
  st.summary = #st.missing == 0 and 'complete' or (any and 'partial' or 'none')
  if st.current and st.current ~= 'specs/' .. name then
    st.mismatch = st.current
  end
  return st
end

--- Read the repository and a fresh snapshot, then the status (async).
--- cb({repo, snapshot, status} | {error}).
function M.inspect(checkout, name, checkouts, cb)
  spawn(function()
    local repo = read_repo_co(checkout, set_of(checkouts))
    if repo.error then
      return { error = repo.error }
    end
    local snap, err = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    if not snap then
      return { error = 'Herdr snapshot: ' .. tostring(err), repo = repo }
    end
    return { repo = repo, snapshot = snap, status = M.status(repo, name, snap, checkouts) }
  end, cb)
end

---------------------------------------------------------------------------
-- Action log (R10)
---------------------------------------------------------------------------

function M.log_path()
  return vim.fn.stdpath('state') .. '/specforge/actions.jsonl'
end

local AUTH = {
  start = 'developer: confirmed dialog', open = 'developer: confirmed dialog',
  start_agent = 'developer: confirmed dialog', close = 'developer: typed name',
  register = 'developer: confirmed dialog', -- Feature 017
}

--- Append one record. Errors are sanitized; no agent output is ever passed.
function M.log(record)
  local steps = {}
  for _, s in ipairs(record.steps or {}) do
    steps[#steps + 1] = { step = s.step, ok = s.ok, error = s.error and herdr._one_line(s.error) or nil,
      skipped = s.skipped and herdr._one_line(s.skipped) or nil }
  end
  local result = record.result
  local auth = record.authorized_by
  if not auth then
    auth = (result == 'cancelled' or result == 'refused') and 'none' or AUTH[record.action] or 'none'
  end
  local line = vim.json.encode({
    time = os.date('!%Y-%m-%dT%H:%M:%SZ'),
    session = { herdr_socket = herdr.socket_path(), nvim_pid = vim.fn.getpid() },
    action = record.action,
    authorized_by = auth,
    project = record.project or vim.NIL,
    feature = record.feature or vim.NIL,
    steps = #steps > 0 and steps or {},
    result = result,
    reason = record.reason and herdr._one_line(record.reason) or nil,
  }) .. '\n'
  local dir = vim.fs.dirname(M.log_path())
  if not registry.ensure_dir(dir) then
    return false
  end
  local fd = uv.fs_open(M.log_path(), 'a', tonumber('600', 8))
  if not fd then
    return false
  end
  uv.fs_write(fd, line, -1)
  uv.fs_close(fd)
  return true
end

---------------------------------------------------------------------------
-- Step runner (T008)
---------------------------------------------------------------------------

local STEP_TEXT = {
  worktree = 'worktree', branch = 'branch', workspace = 'workspace', register = 'registered',
  label = 'feature tag', ['feature.json'] = 'Spec Kit current feature', agent = 'agent', focus = 'focus',
  start_line = 'start line', first_pane = 'first pane',
  tab = 'tab', remove = 'worktree removed', unregister = 'unregistered', unlabel = 'feature tag removed',
}

--- Friendly error text for a Herdr error (contract: Errors).
local function error_text(err, extra)
  local code, msg = err.code, err.message
  if code == 'unsupported_agent_kind' then
    return "Herdr has no agent kind '" .. agents.sanitize(extra or '?') .. "'"
  elseif code == 'not_linked_worktree' then
    return 'Open this feature in a workspace once (w), then close it'
  elseif code == 'dirty_worktree_requires_force' then
    return 'the worktree has changes (Herdr refused to remove it)'
  elseif code == 'transport' then
    return 'no reply from Herdr (' .. msg .. '); outcome re-read, not retried'
  end
  return (code and code ~= '' and (code .. ': ') or '') .. (msg or '')
end

--- Run `steps` (list of {step, run=function(ctx) -> ok, err|nil, skipped})
--- in order inside a coroutine; stop at the first failure. Afterwards
--- re-read Git and a fresh snapshot, log the record and return the outcome.
--- plan: { action, project, feature, checkout, checkouts, authorized_by,
--- steps }.
local function run_co(plan)
  local token, running = herdr.begin_action(plan.action)
  local ctx = { token = token, plan = plan }
  local done, failed = {}, false
  if not token then
    -- Another action (an inbox answer) holds the token: nothing is done.
    done[1] = { step = plan.steps[1] and plan.steps[1].step or 'start', ok = false,
      error = 'another action is running (' .. tostring(running) .. '); try again' }
    failed = true
  end
  local ok_pcall, perr = pcall(function()
    if not token then
      return
    end
    for _, s in ipairs(plan.steps) do
      -- Feature 017: a step that had nothing to do may leave no record
      -- (the tab step when the first pane is reused).
      local ok, err, skipped, omit = s.run(ctx)
      if not (ok and omit) then
        done[#done + 1] = { step = s.step, ok = ok and true or false, error = err, skipped = skipped,
          new_branch = s.new_branch }
      end
      if not ok then
        failed = true
        break
      end
    end
  end)
  herdr.end_action(token)
  if not ok_pcall then
    done[#done + 1] = { step = 'internal', ok = false, error = tostring(perr) }
    failed = true
  end
  local result = 'ok'
  if failed then
    result = #done == 1 and 'failed' or 'partial'
  end
  -- Re-read (constitution III): report what exists, never retry.
  local status
  local repo = read_repo_co(plan.checkout or plan.project, set_of(registry_paths()))
  if not repo.error then
    local snap = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    status = M.status(repo, plan.feature, snap, registry_paths())
    -- Review 1 B1: Herdr may have made the worktree although its reply was
    -- lost. The folder the developer confirmed is registered anyway, so the
    -- feature has a row and w can finish it.
    local want = plan.folder and M.canonical(plan.folder)
    if failed and want and status.worktree and M.canonical(status.worktree) == want and not status.registered
      and not status.main then
      local rok, rerr = registry.add(want)
      done[#done + 1] = { step = 'register', ok = rok and true or false, error = rerr,
        recovered = true }
      status = M.status(repo, plan.feature, snap, registry_paths())
    end
  end
  M.log({ action = plan.action, project = plan.project, feature = plan.feature, steps = done, result = result,
    authorized_by = plan.authorized_by })
  return { result = result, steps = done, status = status, name = plan.feature, ctx = ctx, action = plan.action }
end


--- A refused or cancelled action: logged, nothing sent.
local function refuse(action, project, feature, reason, result)
  M.log({ action = action, project = project, feature = feature, result = result or 'refused', reason = reason })
  return { result = result or 'refused', reason = reason, steps = {}, name = feature }
end
M.refuse = refuse

--- Feature 017 (research R3): register the confirmed worktrees of
--- `project`, one `register` step per path, under the one-action token
--- (local; works without Herdr). A failing path does not stop the others
--- (FR-016). cb({ result, steps, registered = {path…},
--- failed = {{path, error}…} }).
function M.register_worktrees(project, paths, cb)
  spawn(function()
    local token, running = herdr.begin_action('register')
    if not token then
      local out = refuse('register', project, nil, 'another action is running (' .. tostring(running) .. '); try again')
      out.registered, out.failed = {}, {}
      return out
    end
    local steps, registered, failed = {}, {}, {}
    local ok_pcall, perr = pcall(function()
      for _, path in ipairs(paths) do
        local res = await(function(k)
          observer.check_project(path, function(r)
            vim.schedule(function()
              k(r)
            end)
          end)
        end)
        local ok, err = res.ok, res.error
        -- Review 1 N3: register only the path the developer confirmed.
        if ok and res.path ~= path then
          ok, err = false, 'the folder now resolves to ' .. tostring(res.path) .. '; not registered'
        end
        if ok then
          local rok, rerr = registry.add(res.path)
          ok, err = rok and true or false, rerr
        end
        if ok then
          registered[#registered + 1] = res.path
          steps[#steps + 1] = { step = 'register', ok = true }
        else
          -- Review 1 N2: "<path>: <reason>", naming the path once.
          err = tostring(err or 'not registered')
          for _, p in ipairs({ path, res.path }) do
            if type(p) == 'string' then
              local i = err:find(p .. ': ', 1, true)
              if i then
                err = err:sub(i + #p + 2)
              else
                err = err:gsub(': ' .. vim.pesc(p) .. '$', '')
              end
            end
          end
          err = path .. ': ' .. err
          failed[#failed + 1] = { path = path, error = err }
          steps[#steps + 1] = { step = 'register', ok = false, error = err }
        end
      end
    end)
    herdr.end_action(token)
    if not ok_pcall then
      steps[#steps + 1] = { step = 'internal', ok = false, error = tostring(perr) }
      failed[#failed + 1] = { path = '?', error = tostring(perr) }
    end
    local result = #failed == 0 and 'ok' or (#registered > 0 and 'partial' or 'failed')
    M.log({ action = 'register', project = project, steps = steps, result = result })
    return { result = result, steps = steps, registered = registered, failed = failed, action = 'register' }
  end, cb)
end

--- Summary text of an outcome for the dashboard's message line.
function M.describe(out)
  if out.error then
    return 'Internal error: ' .. herdr._one_line(out.error)
  end
  local name = agents.sanitize(out.name or '?')
  if out.result == 'refused' or out.result == 'cancelled' then
    return name .. ': ' .. out.result .. (out.reason and (' — ' .. agents.sanitize(out.reason)) or '')
  end
  local okp, notes, fail = {}, {}, nil
  for _, s in ipairs(out.steps) do
    if s.ok and s.skipped and s.step == 'first_pane' then
      notes[#notes + 1] = agents.sanitize(s.skipped) -- Feature 017: "first pane not empty: <reason>"
    elseif s.ok and s.skipped then
      notes[#notes + 1] = (STEP_TEXT[s.step] or s.step) .. ' skipped (' .. agents.sanitize(s.skipped) .. ')'
    elseif s.ok then
      okp[#okp + 1] = s.new_branch and 'branch, worktree' or (STEP_TEXT[s.step] or s.step)
    else
      fail = 'FAILED ' .. (STEP_TEXT[s.step] or s.step) .. ': ' .. herdr._one_line(s.error or '?')
    end
  end
  local st = out.status
  if fail and out.steps[1] and out.steps[1].step == 'worktree' and not out.steps[1].ok and st and st.worktree then
    -- Review 1 N3: the reply failed, but Herdr made the worktree.
    notes[#notes + 1] = 'the worktree exists although Herdr\'s reply failed'
  end
  local text = name .. ': ' .. (#okp > 0 and ('done ' .. table.concat(okp, ', ')) or 'nothing done')
  if #notes > 0 then
    text = text .. '; ' .. table.concat(notes, '; ')
  end
  -- Feature 017 (FR-016a): A opened the workspace, then the agent failed.
  local agent_after_open = false
  if fail and out.action == 'start_agent' then
    local opened_ws, agent_failed = false, false
    for _, s in ipairs(out.steps) do
      if s.ok and (s.step == 'workspace' or s.step == 'worktree') then
        opened_ws = true
      elseif not s.ok and s.step == 'agent' then
        agent_failed = true
      end
    end
    agent_after_open = opened_ws and agent_failed
  end
  -- Review 1 N1: A stopped before its agent step.
  local agent_not_run = false
  if fail and out.action == 'start_agent' then
    agent_not_run = true
    for _, s in ipairs(out.steps) do
      if s.step == 'agent' then
        agent_not_run = false
      end
    end
  end
  if fail then
    text = text .. '; ' .. fail
    if agent_not_run then
      text = text .. '; agent not started'
    end
    if agent_after_open then
      text = text .. '. Start the agent again (in the first pane if it is idle, otherwise in a new tab): '
        .. require('specforge.ui').hint_text({ { 'A', 'agent' } })
    elseif st and #st.missing > 0 then
      text = text .. '. Missing now: ' .. M.part_text(st.missing) .. '. To finish, on the feature: '
        .. require('specforge.ui').hint_text({ { 'w', 'workspace' } })
    end
  end
  return text
end

---------------------------------------------------------------------------
-- Steps shared by the actions
---------------------------------------------------------------------------

local function step_register(path_fn)
  return {
    step = 'register',
    run = function(ctx)
      local path = M.canonical(path_fn(ctx))
      if not path then
        return false, 'worktree folder unknown'
      end
      local ok, why = M.folder_ok(path, registry_paths(), { exists_ok = true })
      if not ok then
        return true, nil, why .. '; not registered'
      end
      local rok, rerr = registry.add(path)
      if not rok then
        return false, rerr
      end
      return true
    end,
  }
end

local function step_label(name)
  return {
    step = 'label',
    run = function(ctx)
      local err = act(ctx.token, 'workspace.report_metadata',
        { workspace_id = ctx.workspace_id, source = M.SOURCE, tokens = { [M.TOKEN] = name } })
      if err then
        return false, error_text(err)
      end
      return true
    end,
  }
end

local function step_focus()
  return {
    step = 'focus',
    run = function(ctx)
      local err = act(ctx.token, 'workspace.focus', { workspace_id = ctx.workspace_id })
      if err then
        return false, error_text(err)
      end
      return true
    end,
  }
end

--- worktree.create at `folder`; with base when the branch is new.
local function step_create(repo, name, folder, base)
  return {
    step = 'worktree',
    new_branch = base ~= nil or nil, -- with a base, Herdr creates the branch
    run = function(ctx)
      local params = { cwd = repo.main_checkout, branch = name, path = folder, label = name, focus = false }
      if base then
        params.base = base
      end
      local err, res = act(ctx.token, 'worktree.create', params)
      if err then
        return false, error_text(err)
      end
      local ws = type(res.workspace) == 'table' and res.workspace.workspace_id
      if type(ws) ~= 'string' then
        return false, 'incompatible Herdr interface: worktree_created without workspace.workspace_id'
      end
      ctx.workspace_id = ws
      ctx.root_pane = type(res.root_pane) == 'table' and res.root_pane.pane_id or nil
      ctx.folder = folder
      return true
    end,
  }
end

--- R4: write the git-ignored .specify/feature.json in a new worktree.
local function step_feature_json(name)
  return {
    step = 'feature.json',
    run = function(ctx)
      local folder = ctx.folder
      local code = git(folder, 'check-ignore', '-q', '.specify/feature.json')
      if code ~= 0 then
        return true, nil, 'feature.json is not ignored by Git here'
      end
      local dir = observer.join(folder, '.specify')
      local real = uv.fs_realpath(dir)
      if real and not observer.contains(folder, real) then
        return true, nil, '.specify leads outside the worktree'
      end
      if not real then
        local ok = registry.ensure_dir(dir)
        if not ok then
          return false, 'cannot create ' .. dir
        end
      end
      local file = observer.join(dir, 'feature.json')
      local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
      local fd, ferr = uv.fs_open(file, flags, tonumber('644', 8))
      if not fd then
        return true, nil, 'feature.json already exists (' .. observer.short_err(ferr) .. ')'
      end
      uv.fs_write(fd, vim.json.encode({ feature_directory = 'specs/' .. name }) .. '\n', 0)
      uv.fs_close(fd)
      return true
    end,
  }
end

---------------------------------------------------------------------------
-- First pane decision (Feature 017, research R5; best-effort)
---------------------------------------------------------------------------

-- The endings of a shell prompt line with nothing typed after it.
M.PROMPT_CHARS = { '$', '%', '#', '>', '❯', '➜', 'λ' }

local function prompt_chars()
  local g = type(vim.g.specforge) == 'table' and vim.g.specforge.prompt_chars or nil
  if type(g) == 'table' and #g > 0 then
    local out = {}
    for _, c in ipairs(g) do
      if type(c) == 'string' and c ~= '' then
        out[#out + 1] = c
      end
    end
    if #out > 0 then
      return out
    end
  end
  return M.PROMPT_CHARS
end

local function absent(v)
  return v == nil or v == vim.NIL
end

--- True when the last non-empty line of a screen ends with a prompt
--- character (check 4).
function M._prompt_ready(text)
  text = (text or ''):gsub('\27%[[0-?]*[ -/]*[@-~]', ''):gsub('\27.?', '')
  local last
  for l in (text .. '\n'):gmatch('([^\n]*)\n') do
    l = l:gsub('\r', ''):gsub('%s+$', '')
    if l ~= '' then
      last = l
    end
  end
  if not last then
    return false
  end
  -- Review 1 L1: a continuation prompt (zsh `dquote>`, `heredoc>`, bash
  -- `>`) means a command is half typed; it is not an empty prompt.
  if last:match('^[%w_ ]*>$') then
    return false
  end
  for _, c in ipairs(prompt_chars()) do
    if last:sub(-#c) == c then
      return true
    end
  end
  return false
end

--- Inside a coroutine: may A start the agent in the first pane of
--- `workspace_id`? Four read-only checks, stopping at the first that is not
--- true; anything unknown means no (FR-011). Returns { pane_id, reuse,
--- reason }.
local function first_pane(snap, workspace_id)
  local function no(reason, pane_id)
    return { pane_id = pane_id, reuse = false, reason = reason }
  end
  if type(snap) ~= 'table' then
    return no('the snapshot could not be read')
  end
  -- 1. single_pane: the only pane of the lowest-numbered tab.
  local tab
  for _, t in ipairs(type(snap.tabs) == 'table' and snap.tabs or {}) do
    if t.workspace_id == workspace_id and type(t.number) == 'number' and (not tab or t.number < tab.number) then
      tab = t
    end
  end
  if not tab then
    return no('the first tab could not be read')
  end
  local panes = {}
  for _, p in ipairs(snap.panes or {}) do
    if p.tab_id == tab.tab_id then
      panes[#panes + 1] = p
    end
  end
  if tab.pane_count ~= 1 or #panes ~= 1 then
    return no('the first tab has more than one pane')
  end
  local p = panes[1]
  local id = p.pane_id
  if type(id) ~= 'string' then
    return no('the first pane could not be read')
  end
  -- 2. no_agent.
  if not absent(p.agent) or not absent(p.display_agent) then
    return no('an agent runs there', id)
  end
  -- 3. no_command: the shell leads the foreground process group.
  local perr, pres = await(function(k)
    herdr.process_info(id, k)
  end)
  local info = not perr and type(pres) == 'table' and (pres.process_info or pres.process) or nil
  if type(info) ~= 'table' or type(info.shell_pid) ~= 'number' or type(info.foreground_process_group_id) ~= 'number' then
    return no('the running command could not be read', id)
  end
  if info.foreground_process_group_id ~= info.shell_pid then
    return no('a command is running', id)
  end
  -- 4. nothing_typed: the screen's last line ends with a prompt.
  local rerr, text = await(function(k)
    herdr.read_pane(id, 'visible', nil, k)
  end)
  if rerr or type(text) ~= 'string' then
    return no('the screen could not be read', id)
  end
  if not M._prompt_ready(text) then
    return no('text is typed at the prompt or the prompt is not recognised', id)
  end
  return { pane_id = id, reuse = true }
end

--- Tests (Q-live-017): run the decision on a fresh snapshot. cb(decision).
function M._first_pane(workspace_id, cb)
  spawn(function()
    local snap = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    return first_pane(snap, workspace_id)
  end, cb)
end

--- Inside an action: decide the first pane of ctx.workspace_id; when it
--- cannot be reused, open a tab. Sets ctx.root_pane, ctx.reused and
--- ctx.first_pane_reason. Returns ok, err.
local function pane_for_agent(ctx, cwd)
  local snap = await(function(k)
    herdr.fresh_snapshot(k)
  end)
  local d = first_pane(snap, ctx.workspace_id)
  if d.reuse then
    ctx.root_pane, ctx.reused = d.pane_id, true
    return true
  end
  ctx.reused, ctx.first_pane_reason = false, d.reason
  local err, res = act(ctx.token, 'tab.create', { workspace_id = ctx.workspace_id, cwd = cwd, focus = true })
  if err then
    return false, error_text(err)
  end
  ctx.root_pane = type(res.root_pane) == 'table' and res.root_pane.pane_id or nil
  return true
end

--- o.after_open (Feature 017): the agent step of A on a feature without a
--- workspace. It uses the root pane worktree.open/create returned; when
--- Herdr said the workspace already existed, the first pane decision runs.
local function step_agent(name, cfg, o)
  o = o or {}
  return {
    step = 'agent',
    run = function(ctx)
      if o.after_open then
        if ctx.already_open then
          local ok, err = pane_for_agent(ctx, ctx.folder)
          if not ok then
            return false, err
          end
        elseif type(ctx.root_pane) ~= 'string' then
          return false, 'incompatible Herdr interface: worktree_opened without root_pane'
        end
      end
      local pane = ctx.root_pane
      if type(pane) ~= 'string' then
        return false, 'no pane to start the agent in'
      end
      -- Herdr agent names are unique (017 dogfooding: a second A on a
      -- feature was refused with agent_name_taken). The first free name of
      -- <kind>-<number>, <kind>-<number>-2, … in a fresh snapshot is used.
      local base = cfg.kind .. '-' .. (number_of(name) or name)
      local used = {}
      local snap = await(function(k)
        herdr.fresh_snapshot(k)
      end)
      for _, a in ipairs(type(snap) == 'table' and snap.agents or {}) do
        if type(a.name) == 'string' then
          used[a.name] = true
        end
      end
      local n = 1
      local function candidate()
        while n <= M.AGENT_NAME_TRIES do
          local nm = n == 1 and base or (base .. '-' .. n)
          n = n + 1
          if not used[nm] then
            return nm
          end
        end
      end
      local params = {
        name = candidate() or base, kind = cfg.kind, args = cfg.args,
        pane_id = pane, timeout_ms = M.AGENT_TIMEOUT_MS,
      }
      local err = act(ctx.token, 'agent.start', params)
      -- Only a definite refusal is retried: agent_pane_busy and
      -- agent_name_taken mean nothing was started. A timeout is never
      -- retried (constitution III).
      -- The budget is measured in real time, requests included (Review 1 N2).
      local t0 = vim.uv.now()
      while err and (err.code == 'agent_pane_busy' and vim.uv.now() - t0 < M.AGENT_READY_MS
          or err.code == 'agent_name_taken') do
        if err.code == 'agent_name_taken' then
          used[params.name] = true
          local nm = candidate()
          if not nm then
            break
          end
          params.name = nm
        else
          await(function(k)
            vim.defer_fn(k, M.AGENT_RETRY_MS)
          end)
        end
        err = act(ctx.token, 'agent.start', params)
      end
      if err and err.code == 'agent_pane_busy' then
        return false, string.format('the new pane did not reach a shell prompt within %d s (agent_pane_busy)',
          math.floor(M.AGENT_READY_MS / 1000))
      end
      if err then
        return false, error_text(err, cfg.kind)
      end
      return true
    end,
  }
end

---------------------------------------------------------------------------
-- Start line (Feature 008, research R4, contracts/start-line.md)
---------------------------------------------------------------------------

M.START_LINE_READY_MS = 30000
M.START_LINE_POLL_MS = 500

--- The preset module for an agent kind, picked like the inbox adapter, or
--- nil when there is none or the developer turned it off.
local function preset_for(kind)
  local inbox = require('specforge.inbox')
  local v = inbox.config().adapters[kind]
  if v == nil or v == false then
    return nil
  end
  local a = inbox.adapter_for(kind)
  if a == require('specforge.adapters.generic') then
    return nil
  end
  return a
end

--- The filled-in start line for a configuration and its preset, or nil and
--- why there is none.
function M.start_line_for(name, cfg)
  local preset = cfg and preset_for(cfg.kind)
  local template
  if cfg and type(cfg.start_line) == 'string' then
    if cfg.start_line == '' then
      return nil, 'start line turned off', preset
    end
    template = cfg.start_line
  elseif preset and type(preset.start_line) == 'string' and preset.start_line ~= '' then
    template = preset.start_line
  else
    return nil, 'no start line for this agent', preset
  end
  return (template:gsub('{name}', function()
    return name
  end)), nil, preset
end

--- Where the screen a start line was not typed into is kept: one file per
--- feature, replaced on the next start of that feature.
function M.start_line_screen_path(name)
  return vim.fn.stdpath('state') .. '/specforge/start-line-' .. name .. '.txt'
end

--- Save the screen the preset refused, so the skip can be explained later.
--- Returns the path, or nil when it could not be written.
local function save_refused_screen(name, text)
  local path = M.start_line_screen_path(name)
  if not registry.ensure_dir(vim.fs.dirname(path)) then
    return nil
  end
  local fd = uv.fs_open(path, 'w', tonumber('600', 8))
  if not fd then
    return nil
  end
  uv.fs_write(fd, text, -1)
  uv.fs_close(fd)
  return path
end

--- Type the start line into the new agent's input, without submitting it.
--- Never fails the start and never retries (constitution III).
local function step_start_line(name, cfg)
  return {
    step = 'start_line',
    run = function(ctx)
      local pane = ctx.root_pane
      local line, why, preset = M.start_line_for(name, cfg)
      local function skip(reason)
        ctx.start_line = { state = 'copied', line = line, pane_id = pane, reason = reason }
        return true, nil, reason
      end
      if not line then
        return skip(why)
      end
      local t0 = vim.uv.now()
      while true do
        local snap, serr = await(function(k)
          herdr.fresh_snapshot(k)
        end)
        if not snap then
          return skip('Herdr went away (' .. herdr._one_line(type(serr) == 'table' and (serr.message or serr.code)
            or tostring(serr)) .. ')')
        end
        local p
        for _, x in ipairs(snap.panes or {}) do
          if x.pane_id == pane then
            p = x
          end
        end
        local pending = false
        for _, a in ipairs(snap.agents or {}) do
          if a.pane_id == pane and a.launch_pending == true then
            pending = true
          end
        end
        local state = p and p.agent_status
        if not p then
          return skip('the agent was not ready (pane gone)')
        elseif state == 'blocked' or state == 'ended' then
          return skip('the agent was not ready (' .. state .. ')')
        elseif not pending and (state == 'idle' or state == 'done') then
          break
        end
        if vim.uv.now() - t0 >= M.START_LINE_READY_MS then
          return skip(string.format('the agent was not ready within %d s', math.floor(M.START_LINE_READY_MS / 1000)))
        end
        await(function(k)
          vim.defer_fn(k, M.START_LINE_POLL_MS)
        end)
      end
      if preset and type(preset.start_ready) == 'function' then
        local rerr, text = await(function(k)
          herdr.read_pane(pane, 'visible', nil, k)
        end)
        local ok, ready = false, false
        if not rerr and type(text) == 'string' then
          ok, ready = pcall(preset.start_ready, vim.split(text, '\n', { plain = true }))
        end
        if not (ok and ready) then
          local why = 'the agent is showing a prompt or its input is not empty'
          local saved = not rerr and type(text) == 'string' and save_refused_screen(name, text)
          return skip(saved and (why .. '; screen saved to ' .. saved) or why)
        end
      end
      local err = act(ctx.token, 'pane.send_input', { pane_id = pane, text = line })
      if err then
        -- No reply: Herdr may have typed it anyway (Review 1 L1).
        if err.code == 'transport' then
          return skip('no reply from Herdr; the line may already be in the agent\'s input, check before pasting')
        end
        return skip(error_text(err))
      end
      ctx.start_line = { state = 'typed', line = line, pane_id = pane }
      return true
    end,
  }
end

local function finish_with(cb)
  return function(out)
    cb(out)
  end
end

---------------------------------------------------------------------------
-- Start (T009)
---------------------------------------------------------------------------

--- Prepare a start: the name, folder and base the confirmation shows.
--- cb({repo, name, folder, base, agent, agent_error} | {error}).
function M.prepare_start(checkout, short, cb)
  local checkouts = registry_paths()
  spawn(function()
    local repo = read_repo_co(checkout, set_of(checkouts))
    if repo.error then
      return { error = repo.error }
    end
    local name = M.next_name(repo, short, checkouts)
    if not M.valid_name(name) then
      return { error = 'not a valid feature name: ' .. agents.sanitize(name) }
    end
    local agent, agent_error = M.agent_config(repo.main_checkout)
    -- Review 1 B1/L4: a feature with the same short name may already exist,
    -- for example after an interrupted start. n then offers to finish it.
    local existing, best = nil, -1
    for b in pairs(repo.branch_set or {}) do
      local num, rest = b:match('^(%d%d%d+)%-(.+)$')
      if rest == short and M.valid_name(b) and tonumber(num) > best then
        existing, best = b, tonumber(num)
      end
    end
    return {
      repo = repo, name = name, folder = M.default_folder(repo, name), base = repo.base_default,
      agent = agent, agent_error = agent_error, existing = existing,
      problem = M.name_in_use(repo, name, checkouts) or select(2, M.folder_ok(M.default_folder(repo, name), checkouts)),
    }
  end, cb)
end

--- Start a feature. opts = { name, folder, base, agent (config or nil) }
--- as confirmed. cb(outcome).
function M.start(checkout, opts, cb)
  spawn(function()
    local checkouts = registry_paths()
    local name = opts.name
    local repo = read_repo_co(checkout, set_of(checkouts))
    if repo.error then
      return refuse('start', checkout, name, repo.error)
    end
    local project = repo.main_checkout
    if not M.valid_name(name) then
      return refuse('start', project, name, 'not a valid feature name')
    end
    -- R5: check again just before creating anything.
    local used = M.name_in_use(repo, name, checkouts)
    if used then
      return refuse('start', project, name, used)
    end
    local folder = M.canonical(opts.folder)
    local fok, fwhy = M.folder_ok(folder, checkouts)
    if not fok then
      return refuse('start', project, name, fwhy)
    end
    if not repo.branch_set[opts.base or ''] then
      return refuse('start', project, name, 'base branch ' .. agents.sanitize(opts.base or '?') .. ' does not exist')
    end
    local steps = {
      step_create(repo, name, folder, opts.base),
      step_register(function(ctx)
        return ctx.folder
      end),
      step_label(name),
      step_feature_json(name),
    }
    if opts.agent then
      steps[#steps + 1] = step_agent(name, opts.agent)
    end
    steps[#steps + 1] = step_focus()
    if opts.agent then
      steps[#steps + 1] = step_start_line(name, opts.agent) -- Feature 008
    end
    local out = run_co({ action = 'start', project = project, feature = name, checkout = project, steps = steps,
      folder = folder })
    if opts.agent then
      out.start_line = out.ctx and out.ctx.start_line
        or { state = 'copied', line = (M.start_line_for(name, opts.agent)), reason = 'the start did not finish' }
    end
    return out
  end, finish_with(cb))
end

---------------------------------------------------------------------------
-- Open in workspace (T015)
---------------------------------------------------------------------------

--- The steps `open` would run for a status, for the confirmation.
--- Returns a list of {step, text}.
function M.open_plan(repo, st, opts)
  opts = opts or {}
  local out = {}
  if st.main then
    return out
  end
  local folder = st.worktree or M.default_folder(repo, st.name)
  if not st.branch then
    out[#out + 1] = { step = 'branch', text = 'Branch    ' .. st.name .. ' (new, from ' .. (opts.base or repo.base_default or '?') .. ')' }
    out[#out + 1] = { step = 'worktree', text = 'Worktree  ' .. folder .. ' (new)' }
  elseif not st.worktree then
    out[#out + 1] = { step = 'worktree', text = 'Worktree  ' .. folder .. ' (new, on the existing branch)' }
  elseif not st.workspace then
    out[#out + 1] = { step = 'workspace', text = 'Workspace one new Herdr workspace in ' .. folder }
  end
  if not st.registered then
    out[#out + 1] = { step = 'register', text = 'Register  ' .. folder }
  end
  if not st.label and not st.label_mismatch then
    out[#out + 1] = { step = 'label', text = 'Tag       ' .. M.TOKEN .. '=' .. st.name }
  end
  return out
end

--- Inside a coroutine: open a feature in its workspace, creating only
--- what is missing. opts = { base, replace_label, agent }. Feature 017
--- (research R4): with opts.agent (a configuration), the agent starts in
--- the new workspace's first pane before the focus step, and the action is
--- logged as start_agent. Nothing is typed (FR-012).
local function open_co(checkout, name, opts)
  local action = opts.agent and 'start_agent' or 'open'
  local checkouts = registry_paths()
  local repo = read_repo_co(checkout, set_of(checkouts))
  if repo.error then
    return refuse(action, checkout, name, repo.error)
  end
  local project = repo.main_checkout
  if not M.valid_name(name) then
    return refuse(action, project, name, 'not a valid feature name')
  end
  local snap, serr = await(function(k)
    herdr.fresh_snapshot(k)
  end)
  if not snap then
    return refuse(action, project, name, 'Herdr snapshot: ' .. tostring(serr))
  end
  local st = M.status(repo, name, snap, checkouts)
  if st.main and not st.workspace then
    return refuse(action, project, name,
      'the feature is checked out in the main checkout; SpecForge opens workspaces only for linked worktrees')
  end
  local steps = {}
  local seed = { workspace_id = st.workspace and st.workspace.workspace_id, folder = st.worktree }
  local only_focus = st.main or (st.summary == 'complete' and not (st.label_mismatch and opts.replace_label))
  if not only_focus then
    if not st.worktree then
      local folder = M.default_folder(repo, name)
      local fok, fwhy = M.folder_ok(folder, checkouts)
      if not fok then
        return refuse(action, project, name, fwhy)
      end
      local base
      if not st.branch then
        base = opts.base or repo.base_default
        if not repo.branch_set[base or ''] then
          return refuse(action, project, name, 'base branch ' .. agents.sanitize(base or '?') .. ' does not exist')
        end
        local used = M.name_in_use(repo, name, {})
        if used then
          return refuse(action, project, name, used)
        end
      end
      steps[#steps + 1] = step_create(repo, name, folder, base)
      seed.create_folder = folder
    elseif not st.workspace then
      steps[#steps + 1] = {
        step = 'workspace',
        run = function(ctx)
          local err, res = act(ctx.token, 'worktree.open',
            { cwd = repo.main_checkout, path = st.worktree, label = name, focus = false })
          if err then
            return false, error_text(err)
          end
          local ws = type(res.workspace) == 'table' and res.workspace.workspace_id
          if type(ws) ~= 'string' then
            return false, 'incompatible Herdr interface: worktree_opened without workspace.workspace_id'
          end
          ctx.workspace_id = ws
          -- Feature 017: the pane A starts the agent in.
          ctx.root_pane = type(res.root_pane) == 'table' and res.root_pane.pane_id or nil
          ctx.already_open = res.already_open == true
          return true
        end,
      }
    end
    if not st.registered and not st.main then
      steps[#steps + 1] = step_register(function(ctx)
        return ctx.folder
      end)
    end
    if not st.label and not st.label_mismatch then
      steps[#steps + 1] = step_label(name)
    elseif st.label_mismatch then
      if opts.replace_label then
        steps[#steps + 1] = step_label(name)
      else
        steps[#steps + 1] = { step = 'label', run = function()
          return true, nil, 'kept hand-set feature tag'
        end }
      end
    end
  end
  if opts.agent then
    steps[#steps + 1] = step_agent(name, opts.agent, { after_open = true })
  end
  steps[#steps + 1] = step_focus()
  for _, s in ipairs(steps) do
    local run = s.run
    s.run = function(ctx)
      ctx.workspace_id = ctx.workspace_id or seed.workspace_id
      ctx.folder = ctx.folder or seed.folder
      return run(ctx)
    end
  end
  return run_co({
    action = action, project = project, feature = name, checkout = project, steps = steps,
    authorized_by = only_focus and 'developer: focus only' or nil, folder = seed.create_folder,
  })
end

--- Open a feature in its workspace, creating only what is missing.
--- opts = { base, replace_label }. cb(outcome).
function M.open(checkout, name, opts, cb)
  opts = opts or {}
  spawn(function()
    return open_co(checkout, name, opts)
  end, finish_with(cb))
end

---------------------------------------------------------------------------
-- Start agent (T018)
---------------------------------------------------------------------------

--- A: start the configured agent for a feature. opts (Feature 017) =
--- { base, replace_label, need_workspace }; need_workspace: refuse when
--- the confirmed workspace is gone (Review 1 L2). base, replace_label: the choices of the open dialog, used when the
--- feature has no workspace yet. Then the workspace is opened and the
--- agent starts in its first pane, as one action (research R4). With a
--- workspace, the agent starts in its first pane when that is an idle,
--- empty shell, else in a new tab (research R5). cb(outcome).
function M.start_agent(checkout, name, cb, opts)
  opts = opts or {}
  spawn(function()
    local checkouts = registry_paths()
    local repo = read_repo_co(checkout, set_of(checkouts))
    if repo.error then
      return refuse('start_agent', checkout, name, repo.error)
    end
    local project = repo.main_checkout
    local cfg, why = M.agent_config(project)
    if not cfg then
      return refuse('start_agent', project, name, why or 'no agent configured')
    end
    local snap, serr = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    if not snap then
      return refuse('start_agent', project, name, 'Herdr snapshot: ' .. tostring(serr))
    end
    local st = M.status(repo, name, snap, checkouts)
    if not st.workspace then
      -- Review 1 L2: the dialog named an existing workspace; it is gone, so
      -- nothing it did not name is created.
      if opts.need_workspace then
        return refuse('start_agent', project, name, 'the workspace was closed · ' .. require('specforge.ui').hint_text({ { 'A', 'agent' } }))
      end
      return open_co(checkout, name, { agent = cfg, base = opts.base, replace_label = opts.replace_label })
    end
    local steps = {
      {
        step = 'first_pane',
        run = function(ctx)
          ctx.workspace_id = st.workspace.workspace_id
          local fresh = await(function(k)
            herdr.fresh_snapshot(k)
          end)
          local d = first_pane(fresh, ctx.workspace_id)
          if d.reuse then
            ctx.root_pane, ctx.reused = d.pane_id, true
            return true
          end
          ctx.reused, ctx.first_pane_reason = false, d.reason
          return true, nil, 'first pane not empty: ' .. d.reason
        end,
      },
      {
        step = 'tab',
        run = function(ctx)
          if ctx.reused then
            return true, nil, nil, true -- nothing to do, no record
          end
          local err, res = act(ctx.token, 'tab.create',
            { workspace_id = st.workspace.workspace_id, cwd = st.worktree, focus = true })
          if err then
            return false, error_text(err)
          end
          ctx.root_pane = type(res.root_pane) == 'table' and res.root_pane.pane_id or nil
          return true
        end,
      },
      step_agent(name, cfg),
    }
    return run_co({ action = 'start_agent', project = project, feature = name, checkout = project, steps = steps })
  end, finish_with(cb))
end

---------------------------------------------------------------------------
-- Close (T021)
---------------------------------------------------------------------------

local BUSY = { working = true, blocked = true }

--- Close a feature's workspace and remove its linked worktree, keeping the
--- branch. confirm(name, k) asks the developer and calls k(typed text).
--- other_busy(), optional, names a working or blocked agent Herdr's
--- snapshot cannot see (Feature 012: one in the Herdr app), or nil.
function M.close(checkout, name, confirm, cb, other_busy)
  spawn(function()
    local checkouts = registry_paths()
    local repo = read_repo_co(checkout, set_of(checkouts))
    if repo.error then
      return refuse('close', checkout, name, repo.error)
    end
    local project = repo.main_checkout
    local snap, serr = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    if not snap then
      return refuse('close', project, name, 'Herdr snapshot: ' .. tostring(serr))
    end
    local st = M.status(repo, name, snap, checkouts)
    -- 1. Main checkout, or no linked worktree: SpecForge never closes that
    -- workspace (FR-010; it may be the repository parent or the one that
    -- runs the dashboard). It only removes the feature's label.
    local ws = st.workspace
    local label_only = not st.worktree or st.main
    if label_only then
      ws = nil
      for _, w in ipairs(snap.workspaces or {}) do
        if token_of(w.tokens) == name then
          ws = w
          break
        end
      end
      if not ws then
        return refuse('close', project, name, st.worktree and 'the feature is in the main checkout and no workspace carries its feature tag'
          or 'the feature has no worktree and no workspace with its feature tag')
      end
    elseif not ws then
      return refuse('close', project, name, 'Open this feature in a workspace once (w), then close it')
    end
    local ws_id = ws.workspace_id

    -- 2 and 3: no working or blocked agent, no changed files. Checked
    -- before the prompt and again after it (Review 1 L1).
    local function blocker(s)
      local other = other_busy and other_busy()
      if other then
        return other
      end
      for _, p in ipairs(s.panes or {}) do
        if p.workspace_id == ws_id and type(p.agent) == 'string' and BUSY[p.agent_status] then
          local who = agents.sanitize(p.display_agent or p.agent)
          return string.format('agent %s (pane %s) is %s', who, agents.sanitize(p.pane_id), p.agent_status)
        end
      end
      if label_only then
        return nil
      end
      local code, out = git(st.worktree, 'status', '--porcelain=v1', '-uall')
      if code ~= 0 then
        return 'git status failed in ' .. st.worktree
      end
      if out ~= '' then
        local paths = {}
        for l in out:gmatch('[^\n]+') do
          paths[#paths + 1] = agents.sanitize(l:sub(4))
        end
        local shown = vim.list_slice(paths, 1, 10)
        return string.format('the worktree has %d changed file%s: %s%s', #paths,
          #paths == 1 and '' or 's', table.concat(shown, ', '), #paths > 10 and ', …' or '')
      end
    end
    local why = blocker(snap)
    if why then
      return refuse('close', project, name, why)
    end
    -- Git-ignored files are deleted with the worktree; they are listed in
    -- the confirmation (Review 1 L2). feature.json is SpecForge's own.
    local ignored = {}
    if not label_only then
      local code, out = git(st.worktree, 'status', '--porcelain=v1', '--ignored')
      if code == 0 then
        for l in out:gmatch('[^\n]+') do
          local path = l:sub(4)
          if l:sub(1, 2) == '!!' and path ~= '.specify/feature.json' then
            ignored[#ignored + 1] = agents.sanitize(path)
          end
        end
      end
    end
    -- 4. The developer types the feature name.
    local typed = await(function(k)
      confirm(name, k, label_only, ignored)
    end)
    if typed ~= name then
      return refuse('close', project, name, typed == nil and 'cancelled' or 'typed name did not match', 'cancelled')
    end
    local snap2, serr2 = await(function(k)
      herdr.fresh_snapshot(k)
    end)
    if not snap2 then
      return refuse('close', project, name, 'Herdr snapshot: ' .. tostring(serr2))
    end
    why = blocker(snap2)
    if why then
      return refuse('close', project, name, why .. ' (changed while the prompt was open)')
    end
    local steps
    if label_only then
      steps = { {
        step = 'unlabel',
        run = function(ctx)
          local err = act(ctx.token, 'workspace.report_metadata',
            { workspace_id = ws_id, source = M.SOURCE, tokens = { [M.TOKEN] = vim.NIL } })
          if err then
            return false, error_text(err)
          end
          return true
        end,
      } }
    else
      steps = {
        {
          step = 'remove',
          run = function(ctx)
            local err = act(ctx.token, 'worktree.remove', { workspace_id = ws_id })
            if err then
              return false, error_text(err)
            end
            return true
          end,
        },
        {
          step = 'unregister',
          run = function()
            local ok, err = registry.remove(st.worktree)
            if not ok then
              return false, err
            end
            return true
          end,
        },
      }
    end
    local out = run_co({ action = 'close', project = project, feature = name, checkout = project, steps = steps })
    out.worktree, out.main_only = st.worktree, label_only
    return out
  end, finish_with(cb))
end

return M
