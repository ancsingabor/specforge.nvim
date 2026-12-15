-- Headless acceptance runner for Feature 001.
--   nvim --headless --clean -l tests/observer.lua
-- Herdr is pointed at a socket that does not exist, so the dashboard's agent
-- rows (Feature 004) read "Herdr unavailable"; tests/agents.lua covers them.
-- Uses isolated editor state and disposable fixtures; exits nonzero on any
-- failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
local TMP = uv.fs_realpath(vim.fn.tempname():match('^(.*)/[^/]*$')) .. '/specforge-test-' .. uv.os_getpid()
vim.fn.mkdir(TMP, 'p')
TMP = uv.fs_realpath(TMP)
-- Never reach a real Herdr session (constitution V): Herdr sets these in
-- every pane. The socket path below does not exist.
vim.env.HERDR_SOCKET_PATH = TMP .. '/no-herdr.sock'
vim.env.HERDR_PANE_ID = nil
local STATE = TMP .. '/state'
vim.env.XDG_STATE_HOME = STATE
-- Feature 012: never reach a real herdr-core (its socket comes from these).
vim.env.HC_SOCKET, vim.env.HC_SESSION, vim.env.XDG_RUNTIME_DIR = nil, nil, nil
vim.opt.runtimepath:prepend(ROOT)
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'

local observer = require('specforge.observer')
local registry = require('specforge.registry')
local dashboard = require('specforge.dashboard')
local S = dashboard._state
local SEP = "\0"

---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------

local results = { passed = 0, failed = 0, failures = {} }
local current

local function fail(msg)
  error({ assertion = msg }, 2)
end

local function check(cond, msg)
  if not cond then
    error({ assertion = msg or 'assertion failed' }, 2)
  end
end

local function eq(actual, expected, msg)
  if not vim.deep_equal(actual, expected) then
    error({ assertion = string.format('%s\n      expected: %s\n      actual:   %s', msg or 'values differ',
      vim.inspect(expected), vim.inspect(actual)) }, 2)
  end
end

local function test(name, fn)
  current = name
  dashboard._reset()
  vim.fn.delete(STATE, 'rf')
  vim.cmd('silent! only')
  vim.cmd('silent! %bwipeout!')
  local ok, err = xpcall(fn, function(e)
    if type(e) == 'table' and e.assertion then
      return e.assertion .. '\n' .. debug.traceback('', 2):match('tests/observer.lua:%d+') or ''
    end
    return tostring(e) .. '\n' .. debug.traceback()
  end)
  if ok then
    results.passed = results.passed + 1
    io.stdout:write('PASS  ' .. name .. '\n')
  else
    results.failed = results.failed + 1
    results.failures[#results.failures + 1] = name
    io.stdout:write('FAIL  ' .. name .. '\n      ' .. tostring(err) .. '\n')
  end
end

local function wait(cond, msg, timeout)
  if not vim.wait(timeout or 10000, cond, 5) then
    fail('timed out: ' .. (msg or '?'))
  end
end

--- Call an async API taking a trailing callback; return its first argument.
local function sync(fn, ...)
  local res, done
  local args = { ... }
  args[#args + 1] = function(r)
    res, done = r, true
  end
  fn(unpack(args))
  wait(function()
    return done
  end, 'async call')
  return res
end

---------------------------------------------------------------------------
-- Fixture helpers
---------------------------------------------------------------------------

local n_fixture = 0
local function fixture_dir(name)
  n_fixture = n_fixture + 1
  local dir = string.format('%s/fx%03d-%s', TMP, n_fixture, name)
  vim.fn.mkdir(dir, 'p')
  return uv.fs_realpath(dir)
end

local function write(path, content)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local f = assert(io.open(path, 'wb'))
  f:write(content or '')
  f:close()
end

local function mkdir(path)
  vim.fn.mkdir(path, 'p')
end

local function symlink(target, path)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  assert(uv.fs_symlink(target, path))
end

local function chmod(path, mode)
  assert(uv.fs_chmod(path, tonumber(mode, 8)))
end

local locked = {}
local function lock(path)
  chmod(path, '000')
  locked[#locked + 1] = path
end
local function unlock_all()
  for _, p in ipairs(locked) do
    pcall(uv.fs_chmod, p, tonumber('755', 8))
  end
  locked = {}
end

--- Minimal SpecForge layout. opts.version sets the reported Spec Kit version.
local function make_project(dir, opts)
  opts = opts or {}
  write(dir .. '/.specify/init-options.json',
    string.format('{"speckit_version": "%s", "feature_numbering": "sequential"}\n', opts.version or '1.4.0'))
  if opts.constitution ~= false then
    write(dir .. '/.specify/memory/constitution.md', '# Constitution\n')
  end
  for name, files in pairs(opts.features or {}) do
    mkdir(dir .. '/specs/' .. name)
    for file, content in pairs(files) do
      write(dir .. '/specs/' .. name .. '/' .. file, content)
    end
  end
  return dir
end

local FULL = { ['spec.md'] = '# Spec\n', ['plan.md'] = '# Plan\n', ['tasks.md'] = '# Tasks\n' }

--- Inventory and bytes of a tree (lstat based; does not follow links).
local function snapshot(dir)
  local snap = {}
  local function walk(path, rel)
    local st = uv.fs_lstat(path)
    if not st then
      return
    end
    if st.type == 'link' then
      snap[rel] = 'link:' .. tostring(uv.fs_readlink(path))
    elseif st.type == 'directory' then
      snap[rel] = 'dir'
      local req = uv.fs_scandir(path)
      if req then
        while true do
          local name = uv.fs_scandir_next(req)
          if not name then
            break
          end
          walk(path .. '/' .. name, rel .. '/' .. name)
        end
      else
        snap[rel] = 'dir(unreadable)'
      end
    elseif st.type == 'file' then
      local f = io.open(path, 'rb')
      snap[rel] = f and ('file:' .. f:read('*a')) or 'file(unreadable)'
      if f then
        f:close()
      end
    else
      snap[rel] = st.type
    end
  end
  walk(dir, '')
  return snap
end

--- Run fn and assert every given checkout is byte-identical afterwards (FR-008).
local function preserving(dirs, label, fn)
  local before = {}
  for _, d in ipairs(dirs) do
    before[d] = snapshot(d)
  end
  local res = { fn() }
  for _, d in ipairs(dirs) do
    eq(snapshot(d), before[d], label .. ' changed repository contents of ' .. d)
  end
  return unpack(res)
end

---------------------------------------------------------------------------
-- Dashboard helpers
---------------------------------------------------------------------------

local function open_dashboard()
  local done
  dashboard.open(function()
    done = true
  end)
  wait(function()
    return done
  end, 'dashboard opening refresh')
end

local function lines()
  return vim.api.nvim_buf_get_lines(S.buf, 0, -1, false)
end

local function text()
  return table.concat(lines(), '\n')
end

local function goto_row(id)
  -- Feature 010: a worktree's rows are nested under its project row; when
  -- the row is not shown, expand every project row and look once more.
  for attempt = 1, 2 do
    for lnum, row in pairs(S.rows) do
      if row.id == id then
        vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
        vim.api.nvim_win_set_cursor(0, { lnum, 0 })
        return row
      end
    end
    if attempt == 1 then
      for _, row in pairs(S.rows) do
        if row.kind == 'project' then
          S.expanded[row.id] = true
        end
      end
      dashboard._render()
    end
  end
  fail('row not found: ' .. id .. '\n' .. text())
end

local function press(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

local function find_feature(obs, id)
  for _, f in ipairs(obs.features) do
    if f.id == id then
      return f
    end
  end
end

local function art(f, file)
  for _, a in ipairs(f.artifacts) do
    if a.rel:match('[^/]+$') == file then
      return a
    end
  end
end

--- Stub vim.ui prompts with queued answers (nil = cancel).
local function answer(inputs, selects)
  local qi, qs = vim.deepcopy(inputs or {}), vim.deepcopy(selects or {})
  vim.ui.input = function(_, cb)
    cb(table.remove(qi, 1))
  end
  vim.ui.select = function(items, _, cb)
    local choice = table.remove(qs, 1)
    cb(choice, choice and vim.fn.index(items, choice) + 1 or nil)
  end
end

local function count(t)
  local n = 0
  for _ in pairs(t) do
    n = n + 1
  end
  return n
end

---------------------------------------------------------------------------
-- Foundations (T003, T004)
---------------------------------------------------------------------------

test('foundation: path containment is component-based', function()
  check(observer.contains('/a/b', '/a/b'))
  check(observer.contains('/a/b', '/a/b/c'))
  check(not observer.contains('/a/b', '/a/bc'))
  check(not observer.contains('/a/b', '/a'))
  check(observer.contains('/', '/x'))
end)

test('foundation: feature folder naming (sequential and timestamp)', function()
  check(observer.is_feature_dir_name('001-alpha'))
  check(observer.is_feature_dir_name('1234-big'))
  check(observer.is_feature_dir_name('20261128-101500-beta'))
  check(not observer.is_feature_dir_name('01-short'))
  check(not observer.is_feature_dir_name('notes'))
  check(not observer.is_feature_dir_name('001-'))
end)

test('foundation: FR-004 phase table', function()
  local P, M, E, U = 'present', 'missing', 'empty', 'unreadable'
  local cases = {
    { { P, M, M }, 'Spec present', true },
    { { P, P, M }, 'Plan present', true },
    { { P, P, P }, 'Task list present', true },
    { { P, E, M }, 'Phase unknown', false, 'Plan is empty' },
    { { P, M, P }, 'Phase unknown', false, 'Plan is missing' },
    { { M, P, M }, 'Phase unknown', false, 'Spec is missing' },
    { { P, P, E }, 'Phase unknown', false, 'Task list is empty' },
    { { M, M, M }, 'Phase unknown', false, 'No phase files' },
    { { E, M, M }, 'Phase unknown', false, 'Spec is empty' },
    { { P, U, P }, 'Phase unknown', false, 'Plan is unreadable' },
    { { P, P, 'unsafe' }, 'Phase unknown', false, 'Task list cannot be read safely' },
  }
  for _, c in ipairs(cases) do
    local label, known, reason = observer.infer_phase({ spec = c[1][1], plan = c[1][2], tasks = c[1][3] })
    eq(label, c[2], 'label for ' .. table.concat(c[1], ','))
    eq(known, c[3], 'known for ' .. table.concat(c[1], ','))
    if c[4] then
      eq(reason, c[4], 'reason for ' .. table.concat(c[1], ','))
    end
  end
end)

test('foundation: dashboard opens, focuses without refresh, shows empty state, closes with q', function()
  vim.cmd('SpecForge')
  wait(function()
    return S.buf and vim.api.nvim_buf_is_valid(S.buf)
  end, 'open')
  local buf = S.buf
  eq(vim.bo[buf].buftype, 'nofile', 'scratch buffer')
  eq(vim.bo[buf].modifiable, false, 'read-only buffer')
  eq(vim.bo[buf].swapfile, false, 'no swap')
  check(text():find('No projects registered', 1, true), 'empty state explained')
  check(text():find('[a] add', 1, true) and text():find('[q] close', 1, true), 'key hints visible')
  for _, k in ipairs({ 'j', 'k', '<CR>', 'a', 'd', 'r', 'x', 'q' }) do
    check(vim.fn.maparg(k, 'n', false, true).buffer == 1, 'buffer-local map ' .. k)
  end
  vim.cmd('SpecForge')
  eq(S.buf, buf, 'focus reuses the open dashboard')
  press('q')
  check(not vim.api.nvim_buf_is_valid(buf), 'q closes the dashboard')
end)

---------------------------------------------------------------------------
-- US1: registered projects together (T005)
---------------------------------------------------------------------------

local function discovery_tree()
  local base = fixture_dir('discovery')
  local approved = base .. '/approved'
  local outside = base .. '/outside'
  make_project(approved .. '/projA', { version = '1.4.0' })
  make_project(approved .. '/deep/x/y/projB', { version = '9.9.9' })
  make_project(approved .. '/client/app')
  make_project(approved .. '/client/app/example')
  mkdir(approved .. '/notproj/sub')
  make_project(outside .. '/projOut')
  symlink(approved, approved .. '/deep/cycle')
  symlink(outside, approved .. '/escape')
  symlink(base .. '/nowhere', approved .. '/broken')
  symlink(approved .. '/projA', approved .. '/alias')
  assert(uv.fs_mkdir(approved .. '/unreadable', tonumber('755', 8)))
  make_project(approved .. '/unreadable/hidden')
  lock(approved .. '/unreadable')
  vim.fn.system({ 'mkfifo', approved .. '/notproj/fifo' })
  return approved, outside
end

test('US1: discovery finds each project once, prunes nested projects, stays inside the root', function()
  local approved, outside = discovery_tree()
  local res = preserving({ approved:gsub('/approved$', '') }, 'discovery', function()
    return sync(observer.discover, approved)
  end)
  eq(res.projects, {
    approved .. '/client/app',
    approved .. '/deep/x/y/projB',
    approved .. '/projA',
  }, 'discovered projects (matching layouts with differing versions; nested skipped)')
  local skipped = {}
  for _, s in ipairs(res.skipped) do
    skipped[vim.fs.basename(s.path)] = s.reason
  end
  check(skipped.escape and skipped.escape:find('outside', 1, true), 'escaping link skipped')
  check(skipped.broken, 'broken link skipped')
  eq(#res.errors, 1, 'one traversal error (unreadable folder)')
  eq(res.errors[1].path, approved .. '/unreadable', 'error names the unreadable folder')
  for _, p in ipairs(res.projects) do
    check(not p:find(outside, 1, true), 'nothing outside the approved root')
  end
  unlock_all()
end)

test('US1: approved root that is itself a project is listed and traversal stops', function()
  local approved = discovery_tree()
  local res = sync(observer.discover, approved .. '/client/app')
  eq(res.projects, { approved .. '/client/app' }, 'root-as-project')
  eq(res.dirs, 1, 'no descent below the project root')
  unlock_all()
end)

test('US1: discovery reads no file outside the root via escaping link', function()
  local approved, outside = discovery_tree()
  local touched = {}
  local orig = {}
  for _, fn in ipairs({ 'fs_scandir', 'fs_open', 'fs_stat', 'fs_lstat' }) do
    orig[fn] = uv[fn]
    uv[fn] = function(path, ...)
      if type(path) == 'string' and path:find(outside, 1, true) == 1 then
        touched[#touched + 1] = fn .. ' ' .. path
      end
      return orig[fn](path, ...)
    end
  end
  local ok, err = pcall(sync, observer.discover, approved)
  for fn, f in pairs(orig) do
    uv[fn] = f
  end
  unlock_all()
  check(ok, type(err) == "table" and err.assertion or tostring(err))
  eq(touched, {}, 'no reads of the external target')
end)

test('US1: register via a, discover via d with approval; aliases and overlapping roots collapse', function()
  local approved = discovery_tree()
  local base = approved:gsub('/approved$', '')
  open_dashboard()
  preserving({ base }, 'register via a', function()
    answer({ approved .. '/alias' })
    press('a')
    wait(function()
      return S.members[approved .. '/projA'] and S.projects[approved .. '/projA'].obs
    end, 'registered via alias')
  end)
  eq(S.order, { approved .. '/projA' }, 'alias registers canonical path')
  check(text():find(approved .. '/projA', 1, true), 'canonical path shown')

  -- d with cancelled approval does nothing
  answer({ approved }, { 'Cancel' })
  press('d')
  wait(function()
    return text():find('Discovery cancelled', 1, true)
  end, 'cancel message')
  eq(#S.order, 1, 'cancelled discovery registered nothing')

  preserving({ base }, 'discover via d', function()
    answer({ approved }, { 'Discover here' })
    press('d')
    wait(function()
      return #S.order == 3 and text():find('Discovery of', 1, true)
    end, 'discovery finished')
  end)
  -- overlapping root: nothing duplicated
  local done
  dashboard.discover_approved(approved .. '/deep', function()
    done = true
  end)
  wait(function()
    return done
  end, 'overlap discovery')
  eq(S.order, { approved .. '/client/app', approved .. '/deep/x/y/projB', approved .. '/projA' }, 'one entry per checkout')
  local entries = registry.list()
  eq(#entries, 3, 'three registry records')
  check(text():find('Discovery error at ' .. approved .. '/unreadable', 1, true), 'traversal error shown with path')
  check(text():find('Discovery skipped 2 link(s): 1 outside the approved folder, 1 broken', 1, true),
    'skipped links summarized in one line\n' .. text())
  check(not text():find('Discovery skipped ' .. approved, 1, true), 'no per-link skip lines')
  unlock_all()
end)

test('US1: unsupported, missing, non-directory and unreadable registrations explain locally', function()
  local base = fixture_dir('unsupported')
  mkdir(base .. '/plain')
  write(base .. '/file.txt', 'x')
  write(base .. '/marker-file/.specify', 'not a dir')
  make_project(base .. '/locked')
  lock(base .. '/locked/.specify')
  make_project(base .. '/good')
  open_dashboard()
  local cases = {
    { base .. '/plain', 'Unsupported layout' },
    { base .. '/nope', 'does not exist' },
    { base .. '/file.txt', 'Not a directory' },
    { base .. '/marker-file', '.specify is not a directory' },
    { base .. '/locked', 'unreadable' },
  }
  for _, c in ipairs(cases) do
    local ok, err = sync(function(cb)
      dashboard.register(c[1], function(o, e)
        cb({ o, e })
      end)
    end)[1], nil
    check(ok == false, 'registration refused for ' .. c[1])
    check(text():find(c[2], 1, true), 'explanation "' .. c[2] .. '" shown for ' .. c[1] .. '\n' .. text())
  end
  eq(#S.order, 0, 'nothing registered')
  sync(function(cb)
    dashboard.register(base .. '/good', cb)
  end)
  eq(S.order, { base .. '/good' }, 'healthy project still registers')
  unlock_all()
end)

test('US1: two git worktrees are separate entries', function()
  local base = fixture_dir('worktrees')
  local main = make_project(base .. '/repo', { features = { ['001-a'] = { ['spec.md'] = 'main copy\n' } } })
  local function git(...)
    local r = vim.system({ 'git', '-C', main, ... }, { text = true }):wait()
    check(r.code == 0, 'git ' .. table.concat({ ... }, ' ') .. ': ' .. (r.stderr or ''))
  end
  git('init', '-q')
  git('-c', 'user.email=t@t', '-c', 'user.name=t', 'add', '.')
  git('-c', 'user.email=t@t', '-c', 'user.name=t', 'commit', '-q', '-m', 'init')
  git('worktree', 'add', '-q', base .. '/wt', '-b', 'wt')
  write(base .. '/wt/specs/001-a/spec.md', 'worktree copy\n')
  local res = sync(observer.discover, base)
  eq(res.projects, { base .. '/repo', base .. '/wt' }, 'one entry per worktree')
end)

test('US1: registry records are hashed, versioned, atomic; temp ignored; corrupt reported', function()
  local p = make_project(fixture_dir('registry') .. '/p')
  check(registry.add(p))
  check(registry.add(p), 'duplicate add is idempotent')
  local file = registry.dir() .. '/' .. vim.fn.sha256(p) .. '.json'
  local rec = vim.json.decode(table.concat(vim.fn.readfile(file), '\n'))
  eq(rec, { schema_version = 1, path = p }, 'record has path and schema version')
  check(registry.dir():find(STATE, 1, true) == 1, 'registry lives in isolated state dir')
  write(registry.dir() .. '/.' .. vim.fn.sha256('/x') .. '.json.tmp.1.2', '{"partial')
  write(registry.dir() .. '/' .. string.rep('a', 64) .. '.json', 'garbage')
  write(registry.dir() .. '/' .. vim.fn.sha256('/other') .. '.json', vim.json.encode({ schema_version = 1, path = '/mismatch' }))
  local entries, errors = registry.list()
  eq(#entries, 1, 'valid entry still listed')
  eq(entries[1].path, p, 'valid entry path')
  eq(#errors, 2, 'corrupt and mismatched records reported individually')
  open_dashboard()
  check(text():find('Registry problems', 1, true), 'registry problems shown')
end)

---------------------------------------------------------------------------
-- US2: inspect features and open originals (T009)
---------------------------------------------------------------------------

local function seeded_project()
  local base = fixture_dir('features')
  local outside = base .. '/outside'
  write(outside .. '/secret.md', 'outside\n')
  local p = make_project(base .. '/proj', {
    features = {
      ['001-alpha'] = vim.tbl_extend('force', FULL, {
        ['research.md'] = 'r', ['data-model.md'] = 'd', ['quickstart.md'] = 'q',
        ['contracts/api.md'] = 'c', ['checklists/requirements.md'] = 'k',
      }),
      ['20261128-101500-beta'] = { ['spec.md'] = '# Beta\n' },
      ['002-plan'] = { ['spec.md'] = 's', ['plan.md'] = 'p' },
      ['003-emptyplan'] = { ['spec.md'] = 's', ['plan.md'] = '  \n\t\n' },
      ['004-conflict'] = { ['spec.md'] = 's', ['tasks.md'] = 't' },
      ['005-planonly'] = { ['plan.md'] = 'p' },
      ['006-emptytasks'] = { ['spec.md'] = 's', ['plan.md'] = 'p', ['tasks.md'] = ' \n' },
      ['009-unreadablespec'] = { ['spec.md'] = 's' },
    },
  })
  mkdir(p .. '/specs/007-empty')
  mkdir(p .. '/specs/notes')
  mkdir(p .. '/specs/008-locked')
  write(p .. '/specs/008-locked/spec.md', 's')
  mkdir(p .. '/specs/010-escape')
  symlink(outside .. '/secret.md', p .. '/specs/010-escape/spec.md')
  write(p .. '/.specify/feature.json', '{"feature_directory": "specs/001-alpha"}')
  lock(p .. '/specs/008-locked')
  lock(p .. '/specs/009-unreadablespec/spec.md')
  return p, base
end

test('US2: every feature folder is observed with inventory, phase and reason', function()
  local p, base = seeded_project()
  local obs = preserving({ base }, 'read_project', function()
    return sync(observer.read_project, p)
  end)
  check(obs.ok, obs.error)
  eq(obs.constitution.state, 'present', 'project constitution observed separately')
  local ids = vim.tbl_map(function(f)
    return f.id
  end, obs.features)
  eq(ids, { '001-alpha', '002-plan', '003-emptyplan', '004-conflict', '005-planonly', '006-emptytasks',
    '007-empty', '008-locked', '009-unreadablespec', '010-escape', '20261128-101500-beta' },
    'all features incl. inactive and timestamp; non-feature folders ignored')
  local expect = {
    ['001-alpha'] = { 'Task list present' },
    ['20261128-101500-beta'] = { 'Spec present' },
    ['002-plan'] = { 'Plan present' },
    ['003-emptyplan'] = { 'Phase unknown', 'Plan is empty' },
    ['004-conflict'] = { 'Phase unknown', 'Plan is missing' },
    ['005-planonly'] = { 'Phase unknown', 'Spec is missing' },
    ['006-emptytasks'] = { 'Phase unknown', 'Task list is empty' },
    ['007-empty'] = { 'Phase unknown', 'No phase files' },
    ['009-unreadablespec'] = { 'Phase unknown', 'Spec is unreadable' },
    ['010-escape'] = { 'Phase unknown', 'Spec cannot be read safely' },
  }
  for id, e in pairs(expect) do
    local f = find_feature(obs, id)
    eq(f.phase, e[1], 'phase of ' .. id)
    if e[2] then
      eq(f.reason, e[2], 'reason of ' .. id)
    end
    check(f.time, 'observation time for ' .. id)
  end
  local locked_f = find_feature(obs, '008-locked')
  check(locked_f.ok == false and locked_f.error:find('cannot be read', 1, true), 'unreadable feature folder reported')
  local alpha = find_feature(obs, '001-alpha')
  local labels = vim.tbl_map(function(a)
    return a.label
  end, alpha.artifacts)
  eq(labels, { 'Spec', 'Plan', 'Task list', 'research.md', 'data-model.md', 'quickstart.md',
    'contracts/api.md', 'checklists/requirements.md' }, 'supporting artifacts inventoried')
  eq(find_feature(obs, '004-conflict').missing, { 'plan.md' }, 'missing artifacts listed')
  unlock_all()
end)

test('US2: dashboard expands with Enter, shows unavailable agent status, opens conflicting files', function()
  local p, base = seeded_project()
  registry.add(p)
  open_dashboard()
  goto_row('p:' .. p)
  press('<CR>')
  check(text():find('Constitution (project)', 1, true), 'constitution shown at project level')
  check(text():find('▾ proj  ' .. p .. '  observed', 1, true), 'project shown by name and canonical path')
  local shown_ids = {}
  for lnum = 1, #lines() do
    local row = S.rows[lnum]
    if row and row.kind == 'feature' then
      shown_ids[#shown_ids + 1] = row.id:match('%z(.*)$')
    end
  end
  eq(shown_ids, { '001-alpha', '002-plan', '003-emptyplan', '004-conflict', '005-planonly', '006-emptytasks',
    '007-empty', '008-locked', '009-unreadablespec', '010-escape', '20261128-101500-beta' },
    'rendered feature identities, in order')
  local beta = find_feature(S.projects[p].obs, '20261128-101500-beta')
  check(text():find('20261128-101500-beta  Spec present — evidence complete · observed '
    .. os.date('%Y-%m-%d %H:%M:%S', beta.time), 1, true), 'rendered feature observation time')
  goto_row('f:' .. p .. SEP .. '004-conflict')
  press('<CR>')
  local t = text()
  check(t:find('004-conflict  Phase unknown — Plan is missing', 1, true), 'conflict reason shown\n' .. t)
  check(t:find('agents: Herdr unavailable', 1, true), 'execution status separate and unavailable\n' .. t)
  local claims = t:lower():gsub('herdr: unavailable — herdr is not running', '')
  check(not claims:find('running') and not claims:find('finished') and not claims:find('blocked'),
    'no execution claims')
  -- full keyboard path: Enter on the artifact row opens the original
  goto_row('a:' .. p .. SEP .. 'specs/004-conflict/spec.md')
  preserving({ base }, 'open via Enter', function()
    press('<CR>')
    wait(function()
      return vim.api.nvim_buf_get_name(0) == p .. '/specs/004-conflict/spec.md'
    end, 'Enter opened the spec')
  end)
  check(vim.api.nvim_get_current_win() ~= vim.fn.bufwinid(S.buf), 'opened in a separate window')
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  for _, file in ipairs({ 'spec.md', 'tasks.md' }) do
    local row = goto_row('a:' .. p .. SEP .. 'specs/004-conflict/' .. file)
    local opened = preserving({ base }, 'open ' .. file, function()
      return sync(function(cb)
        dashboard.activate(function(ok, shown)
          cb({ ok = ok, shown = shown })
        end)
      end)
    end)
    check(opened.ok, 'opened ' .. file)
    eq(vim.api.nvim_buf_get_name(opened.shown.buf), p .. '/specs/004-conflict/' .. file, 'exact original path')
    check(vim.bo[opened.shown.buf].readonly, 'read-only view')
    check(row)
  end
  -- missing plan cannot be opened but navigation continues
  goto_row('a:' .. p .. SEP .. 'specs/004-conflict/plan.md')
  dashboard.activate()
  check(text():find('cannot open: file is missing', 1, true), 'missing file explained')
  goto_row('p:' .. p)
  unlock_all()
end)

test('US2: empty project and project without specs show explained empty lists', function()
  local base = fixture_dir('empty')
  local a = make_project(base .. '/nospecs', { constitution = false })
  local b = make_project(base .. '/emptyspecs')
  mkdir(b .. '/specs')
  registry.add(a)
  registry.add(b)
  open_dashboard()
  goto_row('p:' .. a)
  press('<CR>')
  goto_row('p:' .. b)
  press('<CR>')
  local t = text()
  local _, n = t:gsub('No features: no feature folders under specs/', '')
  eq(n, 2, 'both explain the empty list')
  check(t:find('constitution.md  missing', 1, true), 'missing constitution shown')
end)

test('US2: opening from each worktree opens that worktree copy', function()
  local base = fixture_dir('wt-open')
  local function git(dir, ...)
    local r = vim.system({ 'git', '-C', dir, '-c', 'user.email=t@t', '-c', 'user.name=t', ... }, { text = true }):wait()
    check(r.code == 0, r.stderr)
  end
  local main = make_project(base .. '/repo', { features = { ['001-a'] = { ['spec.md'] = 'main copy\n' } } })
  git(main, 'init', '-q')
  git(main, 'add', '.')
  git(main, 'commit', '-q', '-m', 'init')
  git(main, 'worktree', 'add', '-q', base .. '/wt', '-b', 'wt')
  write(base .. '/wt/specs/001-a/spec.md', 'worktree copy\n')
  write(base .. '/wt/specs/002-only-wt/spec.md', 'only here\n')
  registry.add(main)
  registry.add(base .. '/wt')
  open_dashboard()
  -- Feature 010: the worktree is nested under its project row.
  local t = text()
  check(t:find('▸ repo  ' .. main .. '  ', 1, true), 'project row shows the main checkout path\n' .. t)
  goto_row('p:' .. main)
  press('<CR>')
  t = text()
  check(t:find('    ▸ wt  wt  ' .. base .. '/wt  not observed', 1, true), 'worktree row nested, with branch and path\n' .. t)
  check(find_feature(S.projects[base .. '/wt'].obs, '002-only-wt'), 'local feature listed in its worktree')
  check(not find_feature(S.projects[main].obs, '002-only-wt'), 'feature of the other worktree absent')
  for dir, content in pairs({ [main] = 'main copy', [base .. '/wt'] = 'worktree copy' }) do
    if dir ~= main then
      goto_row('p:' .. dir)
      press('<CR>')
    end
    goto_row('f:' .. dir .. SEP .. '001-a')
    press('<CR>')
    goto_row('a:' .. dir .. SEP .. 'specs/001-a/spec.md')
    local res = sync(function(cb)
      dashboard.activate(function(ok, shown)
        cb({ ok = ok, shown = shown })
      end)
    end)
    check(res.ok, 'opened from ' .. dir)
    eq(vim.api.nvim_buf_get_name(res.shown.buf), dir .. '/specs/001-a/spec.md', 'path from the chosen worktree')
    eq(vim.api.nvim_buf_get_lines(res.shown.buf, 0, 1, false)[1], content, 'content of that copy')
  end
end)

---------------------------------------------------------------------------
-- US3: refresh and uncertainty (T013)
---------------------------------------------------------------------------

local function two_projects()
  local base = fixture_dir('refresh')
  local a = make_project(base .. '/approved/a', {
    features = { ['001-x'] = { ['spec.md'] = 's' }, ['002-edit'] = { ['spec.md'] = 's', ['plan.md'] = 'p' } },
  })
  local b = make_project(base .. '/approved/b', { features = { ['001-y'] = FULL } })
  registry.add(a)
  registry.add(b)
  return a, b, base
end

test('US3: one refresh per opening; focus is passive; manual r updates all; no implicit discovery', function()
  local a, b, base = two_projects()
  preserving({ base }, 'opening refresh', open_dashboard)
  eq(S.refreshes, 2, 'one refresh per registered project on opening')
  local t_a = S.projects[a].obs.time
  -- external edits
  write(a .. '/specs/001-x/plan.md', 'p')
  vim.fn.delete(b .. '/specs/001-y/tasks.md')
  write(b .. '/specs/002-new/spec.md', 's')
  make_project(base .. '/approved/c')
  dashboard.open() -- focus
  vim.wait(200)
  eq(S.refreshes, 2, 'focus does not refresh')
  eq(find_feature(S.projects[a].obs, '001-x').phase, 'Spec present', 'unchanged while open')
  vim.api.nvim_exec_autocmds('CursorHold', {})
  vim.api.nvim_exec_autocmds('FocusGained', {})
  vim.wait(100)
  eq(S.refreshes, 2, 'idle/focus events are passive')
  -- in-place content edit of an existing file
  write(a .. '/specs/002-edit/plan.md', '   \n')
  vim.uv.sleep(1100)
  dashboard._render()
  check(not text():find('OUTDATED', 1, true), 'elapsed time alone never marks an observation outdated')
  eq(S.projects[a].obs.time, t_a, 'time unchanged without refresh')
  preserving({ base }, 'manual refresh', function()
    press('r')
    wait(function()
      return S.refreshes == 4
    end, 'manual refresh')
  end)
  eq(find_feature(S.projects[a].obs, '001-x').phase, 'Plan present', 'addition observed')
  eq(find_feature(S.projects[b].obs, '001-y').phase, 'Plan present', 'deletion observed')
  check(find_feature(S.projects[b].obs, '002-new'), 'new feature observed')
  eq(find_feature(S.projects[a].obs, '002-edit').reason, 'Plan is empty', 'in-place content edit observed')
  check(S.projects[a].obs.time > t_a, 'observation time advanced')
  check(not text():find('OUTDATED', 1, true), 'successful refresh shows no outdated marker')
  eq(S.order, { a, b }, 'new unregistered project not added by refresh')
end)

test('US3: close/reopen refreshes; failed later read keeps time and marks outdated; first failure unavailable', function()
  local a, b, base = two_projects()
  open_dashboard()
  local t_b = S.projects[b].obs.time
  dashboard.close()
  write(a .. '/specs/001-x/plan.md', 'p')
  lock(b)
  local before_reopen = S.refreshes
  open_dashboard()
  vim.wait(200)
  eq(S.refreshes - before_reopen, 2, 'reopening refreshes each registered project exactly once')
  eq(find_feature(S.projects[a].obs, '001-x').phase, 'Plan present', 'reopen observed change')
  check(S.projects[b].error, 'failed read reported')
  eq(S.projects[b].obs.time, t_b, 'retained observation keeps original time')
  check(text():find('OUTDATED — ', 1, true), 'outdated marker shown')
  -- first failure: no prior data
  local c = make_project(base .. '/approved/c')
  registry.add(c)
  lock(c)
  dashboard.close()
  open_dashboard()
  check(S.projects[c].obs == nil and S.projects[c].error, 'first failure has no data')
  check(text():find('UNAVAILABLE — ', 1, true), 'unavailable shown')
  -- healthy project remains usable
  goto_row('p:' .. a)
  press('<CR>')
  check(text():find('001-x  Plan present', 1, true), 'healthy project inspectable')
  unlock_all()
end)

test('US3: partial failure keeps successful siblings and prior feature data', function()
  local a = two_projects()
  write(a .. '/specs/002-z/spec.md', 's')
  open_dashboard()
  local z_time = find_feature(S.projects[a].obs, '002-z').time
  vim.uv.sleep(1100)
  lock(a .. '/specs/002-z')
  press('r')
  wait(function()
    return S.refreshes == 4
  end, 'refresh')
  local z = find_feature(S.projects[a].obs, '002-z')
  check(z.ok and z.outdated, 'prior feature data retained as outdated')
  eq(z.phase, 'Spec present', 'prior phase kept')
  eq(z.time, z_time, 'failed feature keeps its original observation time')
  check(find_feature(S.projects[a].obs, '001-x').time > z_time, 'healthy sibling has a new time')
  goto_row('p:' .. a)
  press('<CR>')
  check(text():find('002-z  Spec present — evidence complete · observed ' .. os.date('%Y-%m-%d %H:%M:%S', z_time), 1, true)
    and text():find('OUTDATED — Feature folder cannot be read', 1, true), 'rendered outdated feature with original time')
  eq(find_feature(S.projects[a].obs, '001-x').outdated, nil, 'sibling updated normally')
  check(S.projects[a].error == nil, 'project itself healthy')
  unlock_all()
end)

test('US3: late results after close or superseding refresh are discarded', function()
  local a = two_projects()
  open_dashboard()
  local before = S.projects[a].obs
  local fired = S.refreshes
  dashboard.refresh()
  dashboard.close()
  wait(function()
    return S.refreshes == fired + 2
  end, 'late callbacks fired')
  check(S.projects[a].obs == before, 'late result after close not published')
  open_dashboard()
  local tok = S.projects[a].token
  dashboard.refresh()
  dashboard.refresh()
  wait(function()
    return S.refreshes >= fired + 8
  end, 'both refreshes completed')
  eq(S.projects[a].token, tok + 2, 'only the latest refresh token is current')
  check(not S.projects[a].refreshing, 'not stuck refreshing')
end)

test('US3: redirected checkout is unavailable and its new target is never read', function()
  local a, b, base = two_projects()
  local outside = make_project(base .. '/outside/target', { features = { ['001-evil'] = FULL } })
  open_dashboard()
  local t_a = S.projects[a].obs.time
  assert(uv.fs_rename(a, base .. '/approved/a-moved'))
  symlink(outside, a)
  write(b .. '/specs/002-more/spec.md', 's')
  local touched, orig = {}, {}
  for _, fn in ipairs({ 'fs_scandir', 'fs_open', 'fs_stat', 'fs_lstat' }) do
    orig[fn] = uv[fn]
    uv[fn] = function(path, ...)
      if type(path) == 'string' and path:find(outside, 1, true) == 1 then
        touched[#touched + 1] = fn .. ' ' .. path
      end
      return orig[fn](path, ...)
    end
  end
  local ok, err = pcall(function()
    press('r')
    wait(function()
      return S.refreshes == 4
    end, 'refresh')
    dashboard.close()
    open_dashboard()
    goto_row('p:' .. a)
    press('<CR>')
    goto_row('f:' .. a .. SEP .. '001-x')
    press('<CR>')
    goto_row('a:' .. a .. SEP .. 'specs/001-x/spec.md')
    local res = sync(function(cb)
      dashboard.activate(function(o, _, e)
        cb({ ok = o, err = e })
      end)
    end)
    check(not res.ok and res.err:find('resolves elsewhere', 1, true), 'source opening refused')
  end)
  for fn, f in pairs(orig) do
    uv[fn] = f
  end
  check(ok, type(err) == "table" and err.assertion or tostring(err))
  eq(touched, {}, 'redirected target received no reads')
  check(S.projects[a].error:find('resolves elsewhere', 1, true), 'redirect reported')
  eq(S.projects[a].obs.time, t_a, 'retained observation keeps time (outdated)')
  check(find_feature(S.projects[b].obs, '002-more'), 'healthy checkout updated')
  check(not find_feature(S.projects[a].obs, '001-evil'), 'no data from the target')
end)

---------------------------------------------------------------------------
-- US4: registry recovery and maintenance (T016)
---------------------------------------------------------------------------

--- Run Lua in a separate editor session sharing the isolated state.
--- Child sessions run with the same network/subprocess guards as the parent
--- (FR-008): any call fails the session with exit code 3.
local CHILD_GUARD = [==[
local __calls, __git = {}, 0
for _, g in ipairs({
  { vim.uv, 'new_tcp' }, { vim.uv, 'new_udp' }, { vim.uv, 'new_pipe' }, { vim.uv, 'getaddrinfo' },
  { vim.uv, 'spawn' }, { vim, 'system' }, { vim.fn, 'jobstart' }, { vim.fn, 'system' },
  { vim.fn, 'systemlist' }, { io, 'popen' }, { os, 'execute' },
}) do
  local orig = g[1][g[2]]
  g[1][g[2]] = function(...)
    -- Feature 010 (R1): read-only git run by specforge.workspaces is exempt,
    -- with the pipes and spawn vim.system makes for it.
    local a1 = ...
    -- Feature 012 (R5): read-only hc (ls, get) run by specforge.hcore is
    -- exempt the same way; any other hc subcommand is still caught.
    local hc_read = g[1] == vim and g[2] == 'system' and type(a1) == 'table'
      and a1[1] == require('specforge.hcore').cmd() and (a1[2] == 'ls' or a1[2] == 'get')
      and debug.traceback():find('/lua/specforge/hcore.lua', 1, true)
    if hc_read or (g[1] == vim and g[2] == 'system' and type(a1) == 'table' and a1[1] == 'git'
      and debug.traceback():find('/lua/specforge/workspaces.lua', 1, true)) then
      __git = __git + 1
      local r = { pcall(orig, ...) }
      __git = __git - 1
      if not r[1] then error(r[2], 0) end
      return unpack(r, 2)
    end
    -- Feature 004: the Herdr boundary's local Unix socket is exempt; so is
    -- Feature 012's probe of herdr-core's socket (connect, then close).
    local src = g[2] == 'new_pipe' and debug.getinfo(2, 'S').source or ''
    if __git == 0 and not (src:find('/lua/specforge/herdr.lua', 1, true) or src:find('/lua/specforge/hcore.lua', 1, true)) then
      __calls[#__calls + 1] = g[2]
    end
    return orig(...)
  end
end
]==]

local function session(lua)
  local file = TMP .. '/session-' .. uv.hrtime() .. '.lua'
  write(file, 'vim.opt.runtimepath:prepend(' .. vim.inspect(ROOT) .. ')\n'
    .. 'local function wait(c) assert(vim.wait(10000, c, 5), "timeout") end\n' .. CHILD_GUARD
    .. 'local __ok, __err = pcall(function()\n' .. lua .. '\nend)\n'
    .. 'if #__calls > 0 then io.stderr:write("guarded calls: " .. table.concat(__calls, ",")) os.exit(3) end\n'
    .. 'if not __ok then error(__err) end\n')
  return vim.system({ 'nvim', '--headless', '--clean', '-l', file },
    { env = { XDG_STATE_HOME = STATE }, text = true })
end

local function session_wait(lua)
  local r = session(lua):wait()
  check(r.code == 0, 'session failed: ' .. (r.stderr or '') .. (r.stdout or ''))
  return vim.trim((r.stdout or '') .. (r.stderr or ''))
end

test('FR-008: child-session guard fails a session that starts a process', function()
  local r = session('vim.fn.system({ "true" })'):wait()
  eq(r.code, 3, 'guarded call detected in child session')
  check((r.stderr or ''):find('guarded calls: system', 1, true), 'guard names the call')
end)

test('US4: registration survives restart, removal survives a second restart, repos untouched', function()
  local a, b, base = two_projects()
  vim.fn.delete(STATE, 'rf')
  local snap = snapshot(base)
  session_wait(string.format([[
    local d = require('specforge.dashboard')
    d.open()
    for _, p in ipairs({ %q, %q }) do
      local done; d.register(p, function() done = true end); wait(function() return done end)
    end
  ]], a, b))
  local out = session_wait([==[
    vim.notify = function() end -- messages are also notifications (008); keep the output to the counts
    local d = require('specforge.dashboard')
    local done; d.open(function() done = true end); wait(function() return done end)
    local S = d._state
    io.write(#S.order, ' ', tostring(S.projects[S.order[1]].obs ~= nil), ' ', tostring(S.projects[S.order[2]].obs ~= nil), '\n')
    for lnum, row in pairs(S.rows) do
      if row.id == 'p:' .. S.order[1] then vim.api.nvim_win_set_cursor(0, { lnum, 0 }) end
    end
    vim.ui.select = function(items, _, cb) cb('Remove', 1) end -- x asks first (005 dogfooding, finding 5)
    vim.api.nvim_feedkeys('x', 'x', false)
    io.write(#S.order, '\n')
  ]==])
  eq(out, '2 true true\n1', 'restored both, refreshed both, removed one')
  out = session_wait([==[
    local entries = require('specforge.registry').list()
    io.write(#entries, ' ', entries[1].path)
  ]==])
  eq(out, '1 ' .. b, 'removal persisted across restart')
  eq(snapshot(base), snap, 'repositories intact')
end)

test('US4: removal of a missing checkout, idempotent remove, corrupt records do not hide others', function()
  local a, b, base = two_projects()
  vim.fn.delete(base .. '/approved/a', 'rf')
  open_dashboard()
  check(S.projects[a].error:find('missing', 1, true), 'missing checkout reported')
  goto_row('m:' .. a) -- Feature 010: a missing folder has its own row (R4)
  answer(nil, { 'Remove' }) -- x asks first (005 dogfooding, finding 5)
  press('x')
  eq(S.order, { b }, 'missing checkout removed by stored identity')
  check(registry.remove(a), 'repeated removal is idempotent')
  write(registry.dir() .. '/' .. string.rep('b', 64) .. '.json', '{')
  dashboard.close()
  open_dashboard()
  eq(S.order, { b }, 'other entry still listed')
  eq(#S.registry_errors, 1, 'corrupt record surfaced')
end)

test('US4: concurrent sessions keep unrelated registrations', function()
  local base = fixture_dir('concurrent')
  local procs, paths = {}, {}
  for i = 1, 6 do
    paths[i] = make_project(base .. '/p' .. i)
  end
  for i = 1, 6 do
    procs[i] = session(string.format('assert(require("specforge.registry").add(%q))', paths[i]))
  end
  for _, p in ipairs(procs) do
    local r = p:wait()
    check(r.code == 0, 'concurrent add succeeded: ' .. (r.stderr or ''))
  end
  local entries, errors = registry.list()
  eq(#entries, 6, 'all concurrent registrations kept')
  eq(#errors, 0, 'no torn records')
  -- one session removes its entry while another holds an older view
  open_dashboard()
  session_wait(string.format('assert(require("specforge.registry").remove(%q))', paths[1]))
  goto_row('p:' .. paths[2])
  answer(nil, { 'Remove' }) -- x asks first (005 dogfooding, finding 5)
  press('x')
  entries = registry.list()
  eq(#entries, 4, 'each removal unlinked only its own record')
end)

test('US4: removal during refresh is not restored by in-flight results', function()
  local a, b = two_projects()
  open_dashboard()
  local fired = S.refreshes
  dashboard.refresh()
  goto_row('p:' .. a)
  answer(nil, { 'Remove' }) -- x asks first (005 dogfooding, finding 5)
  press('x')
  wait(function()
    return S.refreshes == fired + 2
  end, 'in-flight refresh completed')
  check(S.projects[a] == nil and not S.members[a], 'removed project not restored')
  check(not text():find(a .. ' ', 1, true), 'removed project not rendered')
  check(S.projects[b].obs, 'other project still observed')
  eq(#registry.list(), 1, 'registry consistent')
end)

---------------------------------------------------------------------------
-- SC-004 / FR-008: every operation individually; offline, no subprocesses
---------------------------------------------------------------------------

local PLUGIN_FILES = { 'plugin/specforge.lua', 'lua/specforge/observer.lua', 'lua/specforge/registry.lua',
  'lua/specforge/dashboard.lua' }

test('FR-008: plugin source uses no network, subprocess or LLM interfaces', function()
  local forbidden = { 'new_tcp', 'new_udp', 'getaddrinfo', 'tcp_connect', 'uv.spawn', 'vim.system', 'jobstart',
    'fn.system', 'io.popen', 'os.execute', 'termopen', 'curl', 'http', 'socket' }
  for _, rel in ipairs(PLUGIN_FILES) do
    local src = table.concat(vim.fn.readfile(ROOT .. '/' .. rel), '\n')
    for _, word in ipairs(forbidden) do
      check(not src:find(word, 1, true), rel .. ' mentions ' .. word)
    end
  end
end)

test('SC-004: each observer operation preserves inventory and bytes; no network or process use', function()
  local base = fixture_dir('sc004')
  local root = base .. '/root'
  local a = make_project(root .. '/a', { features = { ['001-x'] = FULL } })
  local b = make_project(root .. '/b', { features = { ['001-y'] = { ['spec.md'] = 's\n' } } })
  local calls = {}
  local guarded = {
    { uv, 'new_tcp' }, { uv, 'new_udp' }, { uv, 'new_pipe' }, { uv, 'getaddrinfo' }, { uv, 'spawn' },
    { vim, 'system' }, { vim.fn, 'jobstart' }, { vim.fn, 'system' }, { vim.fn, 'systemlist' },
    { io, 'popen' }, { os, 'execute' },
  }
  local saved, in_git = {}, 0
  for i, g in ipairs(guarded) do
    saved[i] = g[1][g[2]]
    g[1][g[2]] = function(...)
      -- Feature 010 (R1): read-only git run by specforge.workspaces for the
      -- project tree is exempt, with the pipes and spawn vim.system makes.
      local a1 = ...
      if g[1] == vim and g[2] == 'system' and type(a1) == 'table' and a1[1] == 'git'
        and debug.traceback():find('/lua/specforge/workspaces.lua', 1, true) then
        in_git = in_git + 1
        local r = { pcall(saved[i], ...) }
        in_git = in_git - 1
        if not r[1] then
          error(r[2], 0)
        end
        return unpack(r, 2)
      end
      -- Feature 004: pipes opened by the Herdr boundary (a local Unix socket,
      -- here one that does not exist) are exempt.
      if in_git == 0 and not (g[2] == 'new_pipe' and debug.getinfo(2, 'S').source:find('/lua/specforge/herdr.lua', 1, true)) then
        calls[#calls + 1] = g[2]
      end
      return saved[i](...)
    end
  end
  local labels = {}
  local function op(label, fn)
    labels[#labels + 1] = label
    -- deliberate fixture edit, then snapshot immediately before the operation
    write(b .. '/specs/001-y/notes-' .. #labels .. '.txt', label)
    preserving({ base }, label, fn)
  end
  local function dash()
    vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  end
  local ok, err = pcall(function()
    op('open dashboard (US3)', open_dashboard)
    op('register with a (US1)', function()
      answer({ a })
      press('a')
      wait(function()
        return S.projects[a] and S.projects[a].obs
      end, 'registered')
    end)
    op('discover with d (US1)', function()
      answer({ root }, { 'Discover here' })
      press('d')
      wait(function()
        return S.members[b] and S.projects[b] and S.projects[b].obs
      end, 'discovered')
    end)
    op('focus (US3)', function()
      dashboard.open()
    end)
    op('expand project (US2)', function()
      goto_row('p:' .. a)
      press('<CR>')
    end)
    op('expand feature (US2)', function()
      goto_row('f:' .. a .. SEP .. '001-x')
      press('<CR>')
    end)
    op('open source with Enter (US2)', function()
      goto_row('a:' .. a .. SEP .. 'specs/001-x/spec.md')
      press('<CR>')
      wait(function()
        return vim.api.nvim_buf_get_name(0) == a .. '/specs/001-x/spec.md'
      end, 'source opened')
    end)
    op('refresh with r (US3)', function()
      dash()
      local n = S.refreshes
      press('r')
      wait(function()
        return S.refreshes == n + 2
      end, 'refresh')
    end)
    op('close with q (US3)', function()
      dash()
      press('q')
    end)
    op('reopen (US3)', open_dashboard)
    op('remove with x (US4)', function()
      goto_row('p:' .. b)
      answer(nil, { 'Remove' }) -- x asks first (005 dogfooding, finding 5)
      press('x')
    end)
  end)
  for i, g in ipairs(guarded) do
    g[1][g[2]] = saved[i]
  end
  check(ok, type(err) == 'table' and err.assertion or tostring(err))
  eq(calls, {}, 'observer operations used no network, subprocess or shell interface')
  eq(#labels, 11, 'every operation bracketed individually')
  op('restart in a new editor session (US4)', function()
    session_wait([[
      local d = require('specforge.dashboard')
      local done; d.open(function() done = true end); wait(function() return done end)
    ]])
  end)
end)

---------------------------------------------------------------------------
-- Source boundary (T019 independent checks)
---------------------------------------------------------------------------

test('Boundary: Ex metacharacter path, untrusted modeline, autocommands, swap, modified buffer', function()
  local base = fixture_dir('boundary')
  local p = make_project(base .. "/meta %#|$HOME 'q\" `x`", {
    features = { ['001-m'] = { ['spec.md'] = '# Spec\n\nvim: set ft=evil tabstop=3 :\n', ['plan.md'] = 'plan\n' } },
  })
  registry.add(p)
  vim.g.repo_autocmd_fired = false
  vim.api.nvim_create_autocmd({ 'BufReadPre', 'BufReadPost', 'BufEnter', 'BufWinEnter' }, {
    pattern = '*spec.md',
    callback = function()
      vim.g.repo_autocmd_fired = true
    end,
  })
  open_dashboard()
  goto_row('p:' .. p)
  press('<CR>')
  goto_row('f:' .. p .. SEP .. '001-m')
  press('<CR>')
  goto_row('a:' .. p .. SEP .. 'specs/001-m/spec.md')
  local G = { scope = 'global' }
  vim.api.nvim_set_option_value('modeline', true, G)
  vim.api.nvim_set_option_value('modelines', 5, G)
  vim.api.nvim_set_option_value('eventignore', '', G)
  vim.bo[S.buf].modeline = false -- dashboard-local value must not leak into the global
  local res = preserving({ base }, 'open metachar path', function()
    return sync(function(cb)
      dashboard.activate(function(o, shown, e)
        cb({ ok = o, shown = shown, err = e })
      end)
    end)
  end)
  check(res.ok, tostring(res.err))
  local buf = res.shown.buf
  eq(vim.api.nvim_buf_get_name(buf), p .. '/specs/001-m/spec.md', 'literal path opened')
  check(vim.bo[buf].filetype ~= 'evil' and vim.bo[buf].tabstop ~= 3, 'modeline ignored')
  eq(vim.bo[buf].swapfile, false, 'no swap file')
  check(vim.bo[buf].readonly, 'read-only')
  eq(vim.g.repo_autocmd_fired, false, 'repository autocommands suppressed during load')
  eq(vim.fn.glob(p .. '/specs/001-m/.*.sw?', true, true), {}, 'no swap created in checkout')
  eq(vim.api.nvim_get_option_value('modeline', G), true, 'global modeline preserved')
  eq(vim.api.nvim_get_option_value('modelines', G), 5, 'global modelines preserved')
  eq(vim.api.nvim_get_option_value('eventignore', G), '', 'global eventignore preserved')
  local control = base .. '/control.txt'
  write(control, 'x\n\nvim: set ts=3 :\n')
  local cbuf = vim.fn.bufadd(control)
  vim.bo[cbuf].swapfile = false
  vim.fn.bufload(cbuf)
  eq(vim.bo[cbuf].tabstop, 3, 'later normal buffers still honor modelines')
  -- already modified buffer is preserved
  local plan = vim.fn.bufadd(p .. '/specs/001-m/plan.md')
  vim.fn.bufload(plan)
  vim.bo[plan].swapfile = false
  vim.api.nvim_buf_set_lines(plan, 0, -1, false, { 'unsaved edit' })
  goto_row('a:' .. p .. SEP .. 'specs/001-m/plan.md')
  res = sync(function(cb)
    dashboard.activate(function(o, shown)
      cb({ ok = o, shown = shown })
    end)
  end)
  check(res.ok, 'opened modified buffer')
  eq(res.shown.buf, plan, 'same buffer reused')
  eq(vim.api.nvim_buf_get_lines(plan, 0, -1, false), { 'unsaved edit' }, 'unsaved edit preserved')
  check(vim.bo[plan].modified, 'still modified')
  eq(table.concat(vim.fn.readfile(p .. '/specs/001-m/plan.md'), '\n'), 'plan', 'file on disk unchanged')
end)

test('Boundary: escaping link and vanished file give item errors; navigation stays usable', function()
  local p, base = seeded_project()
  registry.add(p)
  open_dashboard()
  goto_row('p:' .. p)
  press('<CR>')
  goto_row('f:' .. p .. SEP .. '010-escape')
  press('<CR>')
  local row = goto_row('a:' .. p .. SEP .. 'specs/010-escape/spec.md')
  eq(row.art.state, 'unsafe', 'escaping link classified unsafe')
  local res = sync(function(cb)
    dashboard.activate(function(o, _, e)
      cb({ ok = o, err = e })
    end)
  end)
  check(not res.ok and res.err:find('outside', 1, true), 'escaping link refused: ' .. tostring(res.err))
  goto_row('f:' .. p .. SEP .. '002-plan')
  press('<CR>')
  vim.fn.delete(p .. '/specs/002-plan/plan.md')
  goto_row('a:' .. p .. SEP .. 'specs/002-plan/plan.md')
  res = sync(function(cb)
    dashboard.activate(function(o, _, e)
      cb({ ok = o, err = e })
    end)
  end)
  check(not res.ok and res.err:find('no longer available', 1, true), 'vanished file reported')
  check(text():find('ERROR: File is no longer available', 1, true), 'item-level error shown')
  goto_row('p:' .. p)
  press('j')
  check(dashboard._current_row(), 'navigation still works')
  unlock_all()
end)

test('013 V16: the header shows today\'s SpecForge model calls and updates when a call ends; U opens the usage view', function()
  local usage = require('specforge.usage')
  local provider = require('specforge.provider')
  usage.reset_cache()
  local reply = TMP .. '/usage-reply.json'
  local f = assert(io.open(reply, 'wb'))
  f:write('{"meaning":"m","equivalent":"e","undetermined":false}')
  f:close()
  vim.g.specforge = { provider = { 'sh', ROOT .. '/tests/fixtures/fake_provider.sh' }, provider_timeout_ms = 5000 }
  vim.env.SPECFORGE_FAKE_REPLY, vim.env.SPECFORGE_FAKE_MODE = reply, 'reply'
  vim.env.SPECFORGE_FAKE_USAGE = '{"input_tokens":1234,"output_tokens":3,"cache_read_input_tokens":0,'
    .. '"cache_creation_input_tokens":7}'
  open_dashboard()
  local function header()
    for _, l in ipairs(lines()) do
      if l:find('^SpecForge model calls today: ') then
        return l
      end
    end
  end
  eq(header(), 'SpecForge model calls today: none', 'none at first')
  check(text():find('[U] usage', 1, true), 'U in the key hints')
  local done
  provider.run('explanation', 'Explain.', function()
    done = true
  end)
  wait(function()
    return done and header() == 'SpecForge model calls today: 1 · in 1,234 · out 3'
  end, 'the header updated without a refresh: ' .. tostring(header()))
  -- Two calls without usage: — and the unknown count, never 0 (C1).
  os.remove(usage.path())
  usage.reset_cache()
  usage.append({ t = os.time(), kind = 'word', outcome = 'succeeded' })
  usage.append({ t = os.time(), kind = 'judge', outcome = 'failed' })
  wait(function()
    return header() == 'SpecForge model calls today: 2 · in — · out — · 2 with unknown tokens'
  end, 'unknown tokens: ' .. tostring(header()))
  -- Seeded records: the header equals the view's Today figures.
  usage.append({ t = os.time(), project = '/w/a', kind = 'brief', outcome = 'succeeded', ['in'] = 1000, out = 20,
    cr = 0, cw = 0 })
  usage.append({ t = os.time() - 9 * 86400, kind = 'brief', outcome = 'succeeded', ['in'] = 5, out = 5 })
  local today = usage.totals(usage.read().records, os.time()).today
  local want = string.format('SpecForge model calls today: %d · in %s · out %s · %d with unknown tokens', today.calls,
    usage.fmt_count(today['in'], today.n_in), usage.fmt_count(today.out, today.n_out), today.unknown)
  eq(want, 'SpecForge model calls today: 3 · in 1,000 · out 20 · 2 with unknown tokens', 'today by hand')
  wait(function()
    return header() == want
  end, 'the header equals totals.today: ' .. tostring(header()))
  -- U opens the usage view; closing the dashboard drops the redraw hook.
  vim.api.nvim_set_current_win(vim.fn.bufwinid(S.buf))
  vim.api.nvim_feedkeys('U', 'x', false)
  check(vim.api.nvim_buf_get_name(0):find('specforge://usage', 1, true), 'U opened the usage view')
  usage.close_view()
  check(usage.on_change ~= nil, 'the hook is set while the dashboard is open')
  dashboard.close()
  eq(usage.on_change, nil, 'closing the dashboard clears the hook')
  vim.env.SPECFORGE_FAKE_REPLY, vim.env.SPECFORGE_FAKE_MODE, vim.env.SPECFORGE_FAKE_USAGE = nil, nil, nil
  vim.g.specforge = nil
end)

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------

unlock_all()
vim.fn.delete(TMP, 'rf')
io.stdout:write(string.format('\n%d passed, %d failed\n', results.passed, results.failed))
if results.failed > 0 then
  io.stdout:write('Failed: ' .. table.concat(results.failures, '; ') .. '\n')
  os.exit(1)
end
os.exit(0)
