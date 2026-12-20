-- Local Spec Kit reader: path boundaries, discovery and feature observation.
-- Paths and file contents are treated as data. Nothing here writes to a
-- checkout or runs repository code. All filesystem work uses libuv async
-- calls driven by coroutines, so Neovim stays responsive.
local uv = vim.uv

local M = {}

M.MAX_CONCURRENT_READS = 8
M.PHASE_FILES = {
  { rel = 'spec.md', label = 'Spec' },
  { rel = 'plan.md', label = 'Plan' },
  { rel = 'tasks.md', label = 'Task list' },
}
M.SUPPORT_FILES = { 'research.md', 'data-model.md', 'quickstart.md' }
M.SUPPORT_DIRS = { 'contracts', 'checklists' }
M.CONSTITUTION = '.specify/memory/constitution.md'

---------------------------------------------------------------------------
-- Coroutine helpers
---------------------------------------------------------------------------

--- Call an async libuv function from inside a coroutine and wait for it.
local function await(fn, ...)
  local co = coroutine.running()
  assert(co, 'await must run inside a coroutine')
  local n = select('#', ...)
  local args = { ... }
  args[n + 1] = function(...)
    local ok, err = coroutine.resume(co, ...)
    if not ok then
      vim.schedule(function()
        error(err)
      end)
    end
  end
  fn(unpack(args, 1, n + 1))
  return coroutine.yield()
end

--- Await a libuv fs call. Async callbacks receive (err, result); normalize to
--- result or nil, err, code like the synchronous API.
local function afs(fn, ...)
  local err, res = await(fn, ...)
  if err then
    return nil, err, tostring(err):match('^(%u+):')
  end
  return res
end

--- Run fn in a coroutine; cb receives its return value (or an error table).
local function spawn(fn, cb)
  local co = coroutine.create(function()
    local ok, res = pcall(fn)
    if not ok then
      res = { ok = false, error = 'Internal error: ' .. tostring(res) }
    end
    if cb then
      cb(res)
    end
  end)
  local ok, err = coroutine.resume(co)
  if not ok then
    error(err)
  end
end
M._spawn = spawn

---------------------------------------------------------------------------
-- Path boundary checks (T003)
---------------------------------------------------------------------------

function M.join(a, b)
  if a:sub(-1) == '/' then
    return a .. b
  end
  return a .. '/' .. b
end

--- True when path equals root or is a path-component descendant of it.
function M.contains(root, path)
  if path == root then
    return true
  end
  local prefix = root:sub(-1) == '/' and root or (root .. '/')
  return path:sub(1, #prefix) == prefix
end

local function short_err(err)
  if not err then
    return 'unknown error'
  end
  -- libuv messages look like "EACCES: permission denied: /path"
  local code, msg = tostring(err):match('^(%u+): ([^:]+)')
  if code then
    return msg .. ' (' .. code .. ')'
  end
  return tostring(err)
end
M.short_err = short_err

--- Resolve path to its canonical form. Returns real or nil, message, code.
local function realpath(path)
  local real, err, code = afs(uv.fs_realpath, path)
  if not real then
    return nil, short_err(err), code
  end
  return real
end

local function stat(path)
  local st, err, code = afs(uv.fs_stat, path)
  if not st then
    return nil, short_err(err), code
  end
  return st
end

--- Resolve `path` and require it to stay inside `boundary`.
--- Returns real or nil, reason, kind ('absent'|'escape'|'error').
local function resolve_within(boundary, path)
  local real, err, code = realpath(path)
  if not real then
    if code == 'ENOENT' or code == 'ENOTDIR' then
      return nil, 'broken link or vanished path', 'absent'
    end
    return nil, err, 'error'
  end
  if not M.contains(boundary, real) then
    return nil, 'resolves outside its boundary (' .. real .. ')', 'escape'
  end
  return real
end

--- List a directory inside `boundary`. Returns entries {name,type} or nil,
--- reason, kind. kind 'absent' means the path was confirmed missing.
local function list_dir(boundary, path)
  local real, reason, kind = resolve_within(boundary, path)
  if not real then
    return nil, reason, kind
  end
  local st, err = stat(real)
  if not st then
    return nil, err, 'error'
  end
  if st.type ~= 'directory' then
    return nil, 'not a directory', 'unsafe'
  end
  local req, serr = afs(uv.fs_scandir, real)
  if not req then
    return nil, short_err(serr), 'error'
  end
  local entries = {}
  while true do
    local name, typ = uv.fs_scandir_next(req)
    if not name then
      break
    end
    entries[#entries + 1] = { name = name, type = typ }
  end
  table.sort(entries, function(x, y)
    return x.name < y.name
  end)
  return entries, real
end

local WHITESPACE_ONLY = '^%s*$'
local READ_CHUNK = 65536

--- Read a text file inside `boundary` just far enough to classify it.
--- Returns state: 'present' | 'empty' | 'unreadable' | 'unsafe', plus reason.
local function classify_file(boundary, path)
  local real, reason, kind = resolve_within(boundary, path)
  if not real then
    if kind == 'escape' then
      return 'unsafe', reason
    end
    return 'unreadable', reason
  end
  local st, err = stat(real)
  if not st then
    return 'unreadable', err
  end
  if st.type ~= 'file' then
    return 'unsafe', 'not a regular file'
  end
  -- O_NONBLOCK so a file swapped for a FIFO cannot hang the read.
  local flags = bit.bor(uv.constants.O_RDONLY, uv.constants.O_NONBLOCK or 0)
  local fd, oerr = afs(uv.fs_open, real, flags, 0)
  if not fd then
    return 'unreadable', short_err(oerr)
  end
  local result, why = 'empty', nil
  local fst = afs(uv.fs_fstat, fd)
  if not fst or fst.type ~= 'file' then
    result, why = 'unsafe', 'not a regular file'
  else
    local offset = 0
    while true do
      local data, rerr = afs(uv.fs_read, fd, READ_CHUNK, offset)
      if not data then
        result, why = 'unreadable', short_err(rerr)
        break
      end
      if #data == 0 then
        break
      end
      if not data:match(WHITESPACE_ONLY) then
        result = 'present'
        break
      end
      offset = offset + #data
    end
  end
  afs(uv.fs_close, fd)
  return result, why
end

M._await = await
M._resolve_within = resolve_within
M._classify_file = classify_file

--- Check that a stored canonical checkout still resolves to itself.
--- Never enumerates or reads a redirected target.
local function verify_checkout(stored)
  local real, err, code = realpath(stored)
  if not real then
    if code == 'ENOENT' or code == 'ENOTDIR' then
      return nil, 'Checkout is missing: ' .. stored
    end
    return nil, 'Checkout cannot be resolved: ' .. err
  end
  if real ~= stored then
    return nil, 'Checkout path now resolves elsewhere (' .. real .. '); not read. Register the new location explicitly if intended.'
  end
  return real
end
M._verify_checkout = verify_checkout

---------------------------------------------------------------------------
-- Project recognition and discovery (T007)
---------------------------------------------------------------------------

--- Inspect `.specify` under a canonical directory.
--- Returns 'project' | 'none' | 'error', reason.
local function marker_state(dir)
  local marker = M.join(dir, '.specify')
  local lst = afs(uv.fs_lstat, marker)
  if not lst then
    return 'none', 'the .specify directory is missing'
  end
  local entries, reason, kind = list_dir(dir, marker)
  if entries then
    return 'project'
  end
  if kind == 'unsafe' then
    return 'none', '.specify is not a directory'
  end
  if kind == 'escape' then
    return 'error', '.specify ' .. reason
  end
  if kind == 'absent' then
    return 'none', '.specify is a broken link'
  end
  return 'error', 'the .specify directory is unreadable: ' .. reason
end

--- Validate a user-selected checkout (async). cb({ok, path|error}).
function M.check_project(path, cb)
  spawn(function()
    local real, err, code = realpath(path)
    if not real then
      if code == 'ENOENT' then
        return { ok = false, error = 'Path does not exist: ' .. path }
      end
      return { ok = false, error = 'Cannot resolve ' .. path .. ': ' .. err }
    end
    local st, serr = stat(real)
    if not st then
      return { ok = false, error = 'Cannot read ' .. real .. ': ' .. serr }
    end
    if st.type ~= 'directory' then
      return { ok = false, error = 'Not a directory: ' .. real }
    end
    local state, reason = marker_state(real)
    if state == 'project' then
      return { ok = true, path = real }
    elseif state == 'none' then
      return { ok = false, path = real, error = 'Unsupported layout at ' .. real .. ': ' .. reason }
    end
    return { ok = false, path = real, error = 'Cannot inspect ' .. real .. ': ' .. reason }
  end, cb)
end

--- Resolve a root chosen for discovery (async). cb({ok, path|error}).
function M.resolve_root(path, cb)
  spawn(function()
    local real, err = realpath(path)
    if not real then
      return { ok = false, error = 'Cannot resolve ' .. path .. ': ' .. err }
    end
    local st, serr = stat(real)
    if not st then
      return { ok = false, error = serr }
    end
    if st.type ~= 'directory' then
      return { ok = false, error = 'Not a directory: ' .. real }
    end
    return { ok = true, path = real }
  end, cb)
end

--- Walk an approved canonical root with a bounded queue and no depth limit.
--- Stops below recognized projects and continues with siblings on error.
--- cb({root, projects, errors, skipped, dirs, elapsed_ms})
function M.discover(root, cb)
  local started = uv.hrtime()
  local result = { root = root, projects = {}, errors = {}, skipped = {}, dirs = 0 }
  local queue, head, tail = { root }, 1, 1
  local visited = { [root] = true }
  local running, finished = 0, false

  local function finish()
    if finished then
      return
    end
    finished = true
    table.sort(result.projects)
    result.elapsed_ms = (uv.hrtime() - started) / 1e6
    cb(result)
  end

  local function visit(dir)
    result.dirs = result.dirs + 1
    local state, reason = marker_state(dir)
    if state == 'project' then
      result.projects[#result.projects + 1] = dir
      return -- a recognized project ends traversal of its subtree
    elseif state == 'error' then
      result.errors[#result.errors + 1] = { path = dir, error = reason }
      return
    end
    local entries, lerr = list_dir(root, dir)
    if not entries then
      result.errors[#result.errors + 1] = { path = dir, error = lerr }
      return
    end
    for _, e in ipairs(entries) do
      if e.type == 'directory' or e.type == 'link' or e.type == 'unknown' then
        local child = M.join(dir, e.name)
        local real, why, kind = resolve_within(root, child)
        if not real then
          if kind == 'escape' or kind == 'absent' then
            result.skipped[#result.skipped + 1] = { path = child, reason = why, kind = kind }
          else
            result.errors[#result.errors + 1] = { path = child, error = why }
          end
        elseif not visited[real] then
          local st = stat(real)
          if st and st.type == 'directory' then
            visited[real] = true
            tail = tail + 1
            queue[tail] = real
          end
        end
      end
    end
  end

  local pump
  pump = function()
    while running < M.MAX_CONCURRENT_READS and head <= tail do
      local dir = queue[head]
      queue[head] = nil
      head = head + 1
      running = running + 1
      spawn(function()
        visit(dir)
      end, function(res)
        if type(res) == 'table' and res.ok == false then
          result.errors[#result.errors + 1] = { path = dir, error = res.error }
        end
        running = running - 1
        pump()
      end)
    end
    if running == 0 and head > tail then
      finish()
    end
  end
  pump()
end

---------------------------------------------------------------------------
-- Feature observation (T010, T014)
---------------------------------------------------------------------------

--- Feature directories use the installed sequential (NNN-) or timestamp
--- (YYYYMMDD-HHMMSS-) naming convention.
function M.is_feature_dir_name(name)
  return name:match('^%d%d%d+%-.') ~= nil
end

local UNCERTAIN = { unreadable = 'is unreadable', unsafe = 'cannot be read safely' }

--- Apply the FR-004 table to the three phase-file states.
--- states: { spec=, plan=, tasks= } each 'present'|'missing'|'empty'|
--- 'unreadable'|'unsafe'. Returns label, known(bool), reason.
function M.infer_phase(states)
  local order = { { 'spec', 'Spec' }, { 'plan', 'Plan' }, { 'tasks', 'Task list' } }
  for _, p in ipairs(order) do
    local s = states[p[1]]
    if UNCERTAIN[s] then
      return 'Phase unknown', false, p[2] .. ' ' .. UNCERTAIN[s]
    end
  end
  local spec, plan, tasks = states.spec, states.plan, states.tasks
  if spec == 'missing' and plan == 'missing' and tasks == 'missing' then
    return 'Phase unknown', false, 'No phase files'
  end
  if spec == 'missing' then
    return 'Phase unknown', false, 'Spec is missing'
  end
  if spec == 'empty' then
    return 'Phase unknown', false, 'Spec is empty'
  end
  if plan == 'missing' then
    if tasks == 'missing' then
      return 'Spec present', true, 'Spec is present; plan and task list are missing'
    end
    return 'Phase unknown', false, 'Plan is missing'
  end
  if plan == 'empty' then
    return 'Phase unknown', false, 'Plan is empty'
  end
  if tasks == 'missing' then
    return 'Plan present', true, 'Spec and plan are present; task list is missing'
  end
  if tasks == 'empty' then
    return 'Phase unknown', false, 'Task list is empty'
  end
  return 'Task list present', true, 'Spec, plan and task list are present'
end

local function names_of(entries)
  local set = {}
  for _, e in ipairs(entries) do
    set[e.name] = e
  end
  return set
end

--- Observe one feature directory. Returns a feature observation.
local function read_feature(checkout, specs_real, name)
  local fdir = M.join(specs_real, name)
  local rel_dir = 'specs/' .. name
  local feature = { id = name, dir = rel_dir, artifacts = {}, missing = {} }
  local entries, reason, kind = list_dir(checkout, fdir)
  if not entries then
    feature.ok = false
    feature.error = 'Feature folder cannot be read: ' .. reason
    feature.kind = kind -- Feature 018: 'absent' may be no folder yet (D2)
    return feature
  end
  feature.ok = true
  local present = names_of(entries)
  local states = {}
  for _, pf in ipairs(M.PHASE_FILES) do
    local art = { rel = rel_dir .. '/' .. pf.rel, label = pf.label, phase = true }
    if present[pf.rel] then
      art.state, art.reason = classify_file(checkout, M.join(fdir, pf.rel))
    else
      art.state = 'missing' -- confirmed by a successful folder listing
      feature.missing[#feature.missing + 1] = pf.rel
    end
    local key = pf.rel:gsub('%.md$', '')
    states[key] = art.state
    feature.artifacts[#feature.artifacts + 1] = art
  end
  feature.phase, feature.phase_known, feature.reason = M.infer_phase(states)

  for _, sf in ipairs(M.SUPPORT_FILES) do
    if present[sf] then
      feature.artifacts[#feature.artifacts + 1] = { rel = rel_dir .. '/' .. sf, label = sf, state = 'available' }
    end
  end
  for _, sd in ipairs(M.SUPPORT_DIRS) do
    if present[sd] then
      local sub, serr = list_dir(checkout, M.join(fdir, sd))
      if not sub then
        feature.artifacts[#feature.artifacts + 1] =
          { rel = rel_dir .. '/' .. sd, label = sd .. '/', state = 'unreadable', reason = serr, folder = true }
      else
        for _, e in ipairs(sub) do
          if e.type == 'file' or e.type == 'link' then
            feature.artifacts[#feature.artifacts + 1] =
              { rel = rel_dir .. '/' .. sd .. '/' .. e.name, label = sd .. '/' .. e.name, state = 'available' }
          end
        end
      end
    end
  end
  feature.time = os.time()
  return feature
end

--- Read the project constitution with confirmed absence semantics.
local function read_constitution(checkout)
  local art = { rel = M.CONSTITUTION, label = 'Constitution' }
  local specify = M.join(checkout, '.specify')
  local top, reason = list_dir(checkout, specify)
  if not top then
    art.state, art.reason = 'unreadable', reason
    return art
  end
  if not names_of(top).memory then
    art.state = 'missing'
    return art
  end
  local mem, merr = list_dir(checkout, M.join(specify, 'memory'))
  if not mem then
    art.state, art.reason = 'unreadable', merr
    return art
  end
  if not names_of(mem)['constitution.md'] then
    art.state = 'missing'
    return art
  end
  art.state, art.reason = classify_file(checkout, M.join(checkout, M.CONSTITUTION))
  return art
end

M.RESERVED_PHASE = 'not specified yet'

--- Feature 005 (FR-004): a checkout whose branch is a feature name with no
--- spec folder of that number shows that feature as reserved, "not specified
--- yet". The normal feature replaces it once the folder exists. Pure: the
--- caller passes the branch it read (this module runs no process).
function M.with_reserved(result, branch)
  if type(result) ~= 'table' or not result.ok or result.features_error or type(branch) ~= 'string' then
    return result
  end
  if branch:find('/', 1, true) or not M.is_feature_dir_name(branch) then
    return result
  end
  -- Spec Kit maps a branch to its feature by number (NNN- or timestamp), as
  -- Feature 004's placement does: a feature with the same number wins.
  local function num(id)
    return id:match('^(%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d)%-') or id:match('^(%d%d%d+)%-')
  end
  local n = num(branch)
  for _, f in ipairs(result.features) do
    if f.id == branch or (n and num(f.id) == n) then
      return result
    end
  end
  result.features[#result.features + 1] = {
    id = branch, dir = 'specs/' .. branch, ok = true, reserved = true,
    phase = M.RESERVED_PHASE, phase_known = true, reason = 'no spec folder yet',
    artifacts = {}, missing = {}, time = os.time(),
  }
  table.sort(result.features, function(a, b)
    return a.id < b.id
  end)
  return result
end

--- Read one registered checkout (async).
--- cb(result): result.ok=false with .error on complete failure; otherwise
--- .constitution, .features (each may carry ok=false), .features_error when
--- the specs folder failed, and .time of the successful read.
function M.read_project(stored, cb)
  spawn(function()
    local checkout, verr = verify_checkout(stored)
    if not checkout then
      return { ok = false, path = stored, error = verr }
    end
    local state, mreason = marker_state(checkout)
    if state ~= 'project' then
      return { ok = false, path = stored, error = 'Not a supported project: ' .. mreason }
    end
    local result = { ok = true, path = checkout, features = {} }
    result.constitution = read_constitution(checkout)
    local top = list_dir(checkout, checkout)
    local has_specs = top and names_of(top).specs
    if not top then
      result.features_error = 'Checkout folder cannot be listed'
    elseif has_specs then
      local entries, reason, kind = list_dir(checkout, M.join(checkout, 'specs'))
      if not entries then
        if kind ~= 'absent' then
          result.features_error = 'specs folder cannot be read: ' .. reason
        end
      else
        local specs_real = reason
        for _, e in ipairs(entries) do
          if (e.type == 'directory' or e.type == 'link') and M.is_feature_dir_name(e.name) then
            local real = resolve_within(checkout, M.join(specs_real, e.name))
            local st = real and stat(real)
            if not real then
              result.features[#result.features + 1] = {
                id = e.name, dir = 'specs/' .. e.name, ok = false,
                error = 'Feature folder link is broken or leaves the checkout', artifacts = {}, missing = {},
              }
            elseif st and st.type == 'directory' then
              result.features[#result.features + 1] = read_feature(checkout, specs_real, e.name)
            end
          end
        end
      end
    end
    result.time = os.time()
    return result
  end, cb)
end

---------------------------------------------------------------------------
-- Artifact facts for the continue policy (Feature 007, research R6)
---------------------------------------------------------------------------

M.MAX_TASKS_BYTES = 1048576
M.MAX_TASK_TEXT = 200

--- The first unchecked task of a tasks.md text: {id?, text} or nil.
function M.next_task(content)
  for line in (content or ''):gmatch('[^\n]*') do
    local rest = line:match('^%s*[-*] %[ %]%s*(.*)$')
    if rest then
      local text = require('specforge.agents').sanitize(rest)
      if vim.fn.strchars(text) > M.MAX_TASK_TEXT then
        text = vim.fn.strcharpart(text, 0, M.MAX_TASK_TEXT - 1) .. '…'
      end
      return { id = rest:match('%f[%w](T%d+)%f[%W]'), text = text }
    end
  end
  return nil
end

--- Feature 018 (research R1): the task lines of a tasks.md text, counted
--- with the line pattern of next_task. Returns done, total.
function M.task_counts(content)
  local done, total = 0, 0
  for line in (content or ''):gmatch('[^\n]*') do
    local mark = line:match('^%s*[-*] %[([ xX])%]')
    if mark then
      total = total + 1
      if mark ~= ' ' then
        done = done + 1
      end
    end
  end
  return done, total
end

--- The facts of one feature, read from its files in `checkout` (the
--- worktree or checkout the agent runs in). Only reads. cb(facts) with
--- {feature, workspace, phase, tasks_path, next_task, tasks}, {feature =
--- nil} for an unknown feature, or cb(nil, err) when the folder exists but
--- cannot be read. Feature 018 (data model, Task facts): `tasks` = {state,
--- done, total, reason?}, state no_folder (no entry at all for specs/ or
--- specs/<id>/: a fact, not an error, D2), no_file, empty, progress, done
--- or unreadable.
function M.feature_facts(checkout, feature_id, cb)
  if type(feature_id) ~= 'string' or not checkout then
    return vim.schedule(function()
      cb({ feature = nil, workspace = checkout })
    end)
  end
  spawn(function()
    local function no_folder()
      return { feature = feature_id, workspace = checkout, tasks = { state = 'no_folder' } }
    end
    local specs_lit = M.join(checkout, 'specs')
    local specs_real, why, kind = resolve_within(checkout, specs_lit)
    if not specs_real then
      -- A broken link is an entry (lstat finds it): still an error.
      if kind == 'absent' and not afs(uv.fs_lstat, specs_lit) then
        return no_folder()
      end
      return { err = 'specs folder: ' .. why }
    end
    local f = read_feature(checkout, specs_real, feature_id)
    if not f.ok then
      if f.kind == 'absent' and not afs(uv.fs_lstat, M.join(specs_real, feature_id)) then
        return no_folder()
      end
      return { err = f.error }
    end
    local facts = { feature = feature_id, workspace = checkout, phase = f.phase,
      tasks_path = 'specs/' .. feature_id .. '/tasks.md' }
    local literal = M.join(M.join(specs_real, feature_id), 'tasks.md')
    local real, treason, tkind = resolve_within(checkout, literal)
    local function unreadable(reason)
      facts.tasks = { state = 'unreadable', reason = reason }
      return facts
    end
    if not real then
      if tkind == 'absent' and not afs(uv.fs_lstat, literal) then
        facts.tasks = { state = 'no_file' }
        return facts
      end
      return unreadable(treason)
    end
    local st, serr = stat(real)
    if not st then
      return unreadable(serr)
    elseif st.type ~= 'file' then
      return unreadable('not a file')
    elseif st.size > M.MAX_TASKS_BYTES then
      return unreadable('larger than 1 MiB')
    end
    local fd, oerr = afs(uv.fs_open, real, bit.bor(uv.constants.O_RDONLY, uv.constants.O_NONBLOCK or 0), 0)
    if not fd then
      return unreadable(short_err(oerr))
    end
    local data, rerr = afs(uv.fs_read, fd, st.size, 0)
    afs(uv.fs_close, fd)
    if not data then
      return unreadable(short_err(rerr))
    end
    facts.raw_tasks = data -- parsed on the main loop (vim.fn)
    return facts
  end, function(r)
    vim.schedule(function()
      if r.err or r.ok == false then
        cb(nil, r.err or r.error)
      else
        if r.raw_tasks then
          local done, total = M.task_counts(r.raw_tasks)
          r.tasks = { state = total == 0 and 'empty' or (done == total and 'done' or 'progress'), done = done,
            total = total }
        end
        r.next_task, r.raw_tasks = M.next_task(r.raw_tasks), nil
        cb(r)
      end
    end)
  end)
end

--- Revalidate an artifact before opening it (async).
--- cb({ok, path} | {ok=false, error}). path is the literal original path.
function M.validate_source(stored, rel, cb)
  spawn(function()
    local checkout, verr = verify_checkout(stored)
    if not checkout then
      return { ok = false, error = verr }
    end
    local literal = M.join(checkout, rel)
    local real, reason, kind = resolve_within(checkout, literal)
    if not real then
      if kind == 'absent' then
        return { ok = false, error = 'File is no longer available: ' .. literal }
      end
      return { ok = false, error = 'Refusing to open ' .. literal .. ': ' .. reason }
    end
    local st, serr = stat(real)
    if not st then
      return { ok = false, error = 'Cannot read ' .. literal .. ': ' .. serr }
    end
    if st.type ~= 'file' then
      return { ok = false, error = 'Refusing to open ' .. literal .. ': not a regular file' }
    end
    return { ok = true, path = literal }
  end, cb)
end

return M
