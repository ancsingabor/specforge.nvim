-- Checkout membership, one versioned record per canonical path, stored in
-- Neovim's user state directory (never inside a checkout). Feature 016 adds
-- watch(): one fs_event handle per Neovim on the registry folder, so every
-- open dashboard (and the background watcher) re-reads it when any Neovim
-- registers or removes a checkout (specs/016-projects-sync-across-tabs/
-- contracts/refresh.md, "registry.watch").
local uv = vim.uv

local M = {}

M.SCHEMA_VERSION = 1
local RECORD_PATTERN = '^(%x+)%.json$'

function M.dir()
  return vim.fn.stdpath('state') .. '/specforge/projects'
end

function M.key(path)
  return vim.fn.sha256(path)
end

local function record_path(key)
  return M.dir() .. '/' .. key .. '.json'
end

local function read_all(path)
  local fd, err = uv.fs_open(path, 'r', 0)
  if not fd then
    return nil, err
  end
  local st = uv.fs_fstat(fd)
  local data, rerr = uv.fs_read(fd, st and st.size or 0, 0)
  uv.fs_close(fd)
  if not data then
    return nil, rerr
  end
  return data
end

--- Validate one record file. Returns path or nil, reason.
local function validate(key, data)
  local ok, rec = pcall(vim.json.decode, data)
  if not ok or type(rec) ~= 'table' then
    return nil, 'not valid JSON'
  end
  if rec.schema_version ~= M.SCHEMA_VERSION then
    return nil, 'unsupported schema version ' .. tostring(rec.schema_version)
  end
  if type(rec.path) ~= 'string' or rec.path:sub(1, 1) ~= '/' then
    return nil, 'missing absolute path'
  end
  if M.key(rec.path) ~= key then
    return nil, 'record name does not match its path'
  end
  return rec.path
end

--- List membership. Returns entries {path,key} sorted by path, and errors
--- {file, error} for corrupt records. Temporary records are ignored.
function M.list()
  local entries, errors = {}, {}
  local req = uv.fs_scandir(M.dir())
  if not req then
    return entries, errors
  end
  while true do
    local name, typ = uv.fs_scandir_next(req)
    if not name then
      break
    end
    local key = name:match(RECORD_PATTERN)
    if key and #key == 64 and typ == 'file' then
      local file = M.dir() .. '/' .. name
      local data, err = read_all(file)
      if not data then
        errors[#errors + 1] = { file = file, error = 'unreadable: ' .. tostring(err) }
      else
        local path, verr = validate(key, data)
        if path then
          entries[#entries + 1] = { path = path, key = key }
        else
          errors[#errors + 1] = { file = file, error = verr }
        end
      end
    end
  end
  table.sort(entries, function(a, b)
    return a.path < b.path
  end)
  table.sort(errors, function(a, b)
    return a.file < b.file
  end)
  return entries, errors
end

function M.has(path)
  local data = read_all(record_path(M.key(path)))
  return data ~= nil and validate(M.key(path), data) == path
end

--- mkdir -p that tolerates another session creating the same folders.
local function ensure_dir(dir)
  local path = ''
  for part in dir:gmatch('[^/]+') do
    path = path .. '/' .. part
    local ok, err, code = uv.fs_mkdir(path, tonumber('755', 8))
    if not ok and code ~= 'EEXIST' then
      return nil, err
    end
  end
  local st = uv.fs_stat(dir)
  if not st or st.type ~= 'directory' then
    return nil, 'not a directory: ' .. dir
  end
  return true
end
M.ensure_dir = ensure_dir
M.read_all = read_all

--- Register a canonical checkout. Idempotent. Returns true or nil, error.
function M.add(path)
  if M.has(path) then
    return true
  end
  local dir = M.dir()
  local mk_ok, mk_err = ensure_dir(dir)
  if not mk_ok then
    return nil, 'Cannot create registry folder: ' .. tostring(mk_err)
  end
  local key = M.key(path)
  local tmp = string.format('%s/.%s.json.tmp.%d.%d', dir, key, uv.os_getpid(), uv.hrtime())
  local body = vim.json.encode({ schema_version = M.SCHEMA_VERSION, path = path }) .. '\n'
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
  local fd, err = uv.fs_open(tmp, flags, tonumber('644', 8))
  if not fd then
    return nil, 'Cannot write registry record: ' .. tostring(err)
  end
  local written, werr = uv.fs_write(fd, body, 0)
  local synced = written and uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not written or not synced then
    uv.fs_unlink(tmp)
    return nil, 'Cannot write registry record: ' .. tostring(werr)
  end
  local renamed, rerr = uv.fs_rename(tmp, record_path(key))
  if not renamed then
    uv.fs_unlink(tmp)
    return nil, 'Cannot publish registry record: ' .. tostring(rerr)
  end
  return true
end

--- Remove membership by stored canonical identity. Idempotent; unlinks only
--- the exact record. Returns true or nil, error.
function M.remove(path)
  local ok, err, code = uv.fs_unlink(record_path(M.key(path)))
  if ok or code == 'ENOENT' then
    return true
  end
  return nil, 'Cannot remove registry record: ' .. tostring(err)
end

---------------------------------------------------------------------------
-- Watch (Feature 016, research R2; data-model.md, "Registry watch")
---------------------------------------------------------------------------

M.DEBOUNCE_MS = 1000

local Wt = { handle = nil, target = nil, subs = {}, next_id = 0, timer = nil, failed_logged = false }
M._watch_state = Wt

--- The folder to watch: the registry folder, else the nearest existing
--- ancestor while it is missing. Never creates a folder (FR-011).
local function watch_target()
  local dir = M.dir()
  while dir and dir ~= '' do
    local st = uv.fs_stat(dir)
    if st and st.type == 'directory' then
      return dir
    end
    local up = vim.fs.dirname(dir)
    if up == dir then
      break
    end
    dir = up
  end
  return nil
end

local function close_watch()
  if Wt.handle and not Wt.handle:is_closing() then
    Wt.handle:stop()
    Wt.handle:close()
  end
  Wt.handle, Wt.target = nil, nil
  if Wt.timer and not Wt.timer:is_closing() then
    Wt.timer:stop()
    Wt.timer:close()
  end
  Wt.timer = nil
end

local function fire()
  for _, cb in pairs(vim.tbl_extend('force', {}, Wt.subs)) do
    pcall(cb)
  end
end

local start -- forward

local function fail(reason)
  close_watch()
  if not Wt.failed_logged then
    Wt.failed_logged = true
    vim.schedule(function()
      vim.notify('SpecForge could not watch the project registry (' .. tostring(reason)
        .. '); r and showing the dashboard still refresh it', vim.log.levels.WARN, { title = 'SpecForge' })
    end)
  end
end

local function on_event(err)
  vim.schedule(function()
    if not Wt.handle then
      return
    end
    if err then
      return fail(err)
    end
    -- A nearer folder (or the registry folder itself) appeared while an
    -- ancestor was watched: move, one level at a time if need be (Review 1
    -- L2).
    if Wt.target ~= M.dir() and watch_target() ~= Wt.target then
      close_watch()
      if not start() then
        return
      end
    end
    if not Wt.timer then
      Wt.timer = uv.new_timer()
    end
    Wt.timer:stop()
    Wt.timer:start(M.DEBOUNCE_MS, 0, function()
      vim.schedule(fire)
    end)
  end)
end

start = function()
  local target = watch_target()
  if not target then
    fail('no state folder to watch')
    return nil, 'no state folder to watch'
  end
  local handle, herr = uv.new_fs_event()
  if not handle then
    fail(herr or 'fs_event unavailable')
    return nil, herr or 'fs_event unavailable'
  end
  Wt.handle, Wt.target = handle, target
  local ok, serr = handle:start(target, {}, on_event)
  if not ok then
    fail(serr or 'cannot start the watch')
    return nil, serr or 'cannot start the watch'
  end
  return true
end

--- Call cb() (on the main loop, no arguments) once per debounced burst of
--- changes in the registry folder. Returns the subscription id, plus an
--- error when the watch could not start (the subscription stays, so a
--- later rewatch() can serve it).
function M.watch(cb)
  Wt.next_id = Wt.next_id + 1
  local id = Wt.next_id
  Wt.subs[id] = cb
  local err
  if not Wt.handle then
    local _
    _, err = start()
  end
  return id, err
end

function M.unwatch(id)
  if id == nil then
    return
  end
  Wt.subs[id] = nil
  if next(Wt.subs) == nil then
    close_watch()
  end
end

--- Try again after a failure, or move to a nearer folder, while anyone is
--- subscribed.
function M.rewatch()
  if next(Wt.subs) == nil then
    return
  end
  if Wt.handle and Wt.target ~= watch_target() then
    close_watch()
  end
  if not Wt.handle then
    start()
  end
end

return M
