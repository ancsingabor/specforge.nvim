-- One judge across SpecForge Neovims (Feature 014, dogfooding finding D3).
-- Each Neovim judges in memory only, so with several open (one Herdr plugin
-- tab per project) every turn was judged once per Neovim and, in auto mode,
-- two could reply. For each project, the first Neovim that judges it takes a
-- lock and keeps it while it watches agents; the others leave that project's
-- judge off. A lock whose process is gone is taken over.
--
-- Review 1: L1, the lock is created atomically (a hard link of a file that
-- already holds the PID, so it is never empty), and a stale lock is taken
-- over by one Neovim at a time, under a takeover folder. L2, the lock is
-- per project (a Neovim with the judge off for a project never holds that
-- project's lock) and is given up when this Neovim stops watching
-- (inbox.stop) or exits.
--
-- Feature 019 (research R9, contracts/judge-sharing.md): next to each lock
-- the holder writes `<sha>.holder`, JSON {pid, pane_id, project, time}
-- (mode 0600, through a temporary file and a rename), so other Neovims can
-- say which Herdr tab runs a project's judge. A reader trusts it only when
-- its pid is the lock's and alive. The lock's own format is unchanged.
local uv = vim.uv

local M = {}

local held = {} -- lock path -> true
local held_project = {} -- lock path -> the project it locks (Feature 019)

function M.dir()
  return vim.fn.stdpath('state') .. '/specforge/judge'
end

--- The lock file of a project (its main checkout path, or nil for agents
--- outside any project).
function M.path(project)
  return M.dir() .. '/' .. vim.fn.sha256(project or '') .. '.lock'
end

local function read_pid(path)
  local fd = uv.fs_open(path, 'r', 0)
  if not fd then
    return nil
  end
  local data = uv.fs_read(fd, 32, 0)
  uv.fs_close(fd)
  return tonumber(data and data:match('^%s*(%d+)%s*$'))
end

local function alive(pid)
  -- Signal 0 checks for the process without touching it. EPERM means it
  -- exists but belongs to someone else.
  local ok, err = uv.kill(pid, 0)
  return ok == 0 or (type(err) == 'string' and err:find('EPERM', 1, true) ~= nil)
end

local function unique(path, what)
  return string.format('%s.%s.%d.%d', path, what, uv.os_getpid(), uv.hrtime())
end

--- Create the lock holding this PID, only if there is none (atomic).
local function create(path)
  local tmp = unique(path, 'new')
  local fd = uv.fs_open(tmp, 'w', tonumber('600', 8))
  if not fd then
    return false
  end
  uv.fs_write(fd, tostring(uv.os_getpid()) .. '\n', 0)
  uv.fs_close(fd)
  local ok = uv.fs_link(tmp, path)
  uv.fs_unlink(tmp)
  return ok and true or false
end

--- Replace a stale lock, one Neovim at a time: the takeover folder is the
--- mutex, and the lock is checked again inside it. Without the mutex, two
--- Neovims that both read the same dead PID could each remove a lock the
--- other had just made (Review 1 L1). A takeover folder older than 5 s was
--- left by a crash and is removed.
local function take_stale(path)
  local mutex = path .. '.takeover'
  if not uv.fs_mkdir(mutex, tonumber('700', 8)) then
    local st = uv.fs_stat(mutex)
    if st and os.time() - st.mtime.sec > 5 then
      uv.fs_rmdir(mutex)
    end
    return false
  end
  local pid = read_pid(path)
  local won = false
  if not (pid and alive(pid)) then
    uv.fs_unlink(path)
    won = create(path)
  end
  uv.fs_rmdir(mutex)
  return won
end

local function on_exit()
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = vim.api.nvim_create_augroup('specforge_judgelock', { clear = true }),
    callback = function()
      M.release()
    end,
  })
end

--- Feature 019: the holder file of a project's lock.
function M.holder_path(project)
  return M.dir() .. '/' .. vim.fn.sha256(project or '') .. '.holder'
end

local function read_holder(project)
  local fd = uv.fs_open(M.holder_path(project), 'r', 0)
  if not fd then
    return nil
  end
  local data = uv.fs_read(fd, 4096, 0)
  uv.fs_close(fd)
  local ok, t = pcall(vim.json.decode, data or '')
  return ok and type(t) == 'table' and t or nil
end

--- Write the holder file when it is missing or names another PID or pane.
local function write_holder(project)
  local me = uv.os_getpid()
  local pane = vim.env.HERDR_PANE_ID
  pane = (pane and pane ~= '') and pane or nil
  local cur = read_holder(project)
  if cur and cur.pid == me and (cur.pane_id ~= vim.NIL and cur.pane_id or nil) == pane then
    return
  end
  local path = M.holder_path(project)
  local tmp = path .. '.' .. me .. '.tmp'
  local fd = uv.fs_open(tmp, 'w', tonumber('600', 8))
  if not fd then
    return
  end
  uv.fs_write(fd, vim.json.encode({ pid = me, pane_id = pane or vim.NIL, project = project or vim.NIL,
    time = os.time() }), 0)
  uv.fs_close(fd)
  if not uv.fs_rename(tmp, path) then
    uv.fs_unlink(tmp)
  end
end

--- Feature 019: who holds a project's lock, without taking it: {mine, pid,
--- pane_id}, or nil when no live process holds it. pane_id comes from the
--- holder file only when that file names the lock's PID.
function M.holder(project)
  local pid = read_pid(M.path(project))
  if not (pid and alive(pid)) then
    return nil
  end
  local h = read_holder(project)
  local pane_id = h and h.pid == pid and type(h.pane_id) == 'string' and h.pane_id or nil
  return { mine = pid == uv.os_getpid(), pid = pid, pane_id = pane_id }
end

--- True when this Neovim judges `project`: it holds the project's lock, or
--- takes it now. Returns false and the holder's PID otherwise.
function M.acquire(project)
  local path = M.path(project)
  local me = uv.os_getpid()
  local pid = read_pid(path)
  if pid == me then
    held[path] = true
    held_project[path] = project
    write_holder(project)
    return true
  end
  held[path] = nil
  if pid and alive(pid) then
    return false, pid
  end
  vim.fn.mkdir(M.dir(), 'p', tonumber('700', 8))
  local won
  if pid or uv.fs_stat(path) then
    won = take_stale(path) -- a dead process, or not a lock this module wrote
  else
    won = create(path)
  end
  if won then
    held[path] = true
    held_project[path] = project
    write_holder(project)
    on_exit()
    return true
  end
  pid = read_pid(path) -- another Neovim took it in between
  return false, pid
end

--- Give up every lock this Neovim holds (or only `project`'s).
function M.release(project)
  local me = uv.os_getpid()
  for path in pairs(held) do
    if project == nil or path == M.path(project) then
      if read_pid(path) == me then
        local h = read_holder(held_project[path])
        if h and h.pid == me then
          uv.fs_unlink(M.holder_path(held_project[path]))
        end
        uv.fs_unlink(path)
      end
      held[path] = nil
      held_project[path] = nil
    end
  end
end

return M
