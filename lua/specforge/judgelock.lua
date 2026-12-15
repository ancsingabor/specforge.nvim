-- One judge across SpecForge Neovims (Feature 014, dogfooding finding D3).
-- Each Neovim judges in memory only, so with several open (one Herdr plugin
-- tab per project) every turn was judged once per Neovim and, in auto mode,
-- two could reply. The first Neovim to need the judge takes this lock and
-- keeps it until it exits; the others leave the judge off. A lock whose
-- process is gone is taken over.
local uv = vim.uv

local M = {}

local held = false

function M.path()
  return vim.fn.stdpath('state') .. '/specforge/judge.lock'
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

local function create(path)
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
  local fd = uv.fs_open(path, flags, tonumber('600', 8))
  if not fd then
    return false
  end
  uv.fs_write(fd, tostring(uv.os_getpid()) .. '\n', 0)
  uv.fs_close(fd)
  return true
end

local function on_exit()
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = vim.api.nvim_create_augroup('specforge_judgelock', { clear = true }),
    callback = function()
      M.release()
    end,
  })
end

--- True when this Neovim runs the judge: it holds the lock, or takes it now.
--- Returns false and the holder's PID otherwise.
function M.acquire()
  local path = M.path()
  local me = uv.os_getpid()
  local pid = read_pid(path)
  if pid == me then
    held = true
    return true
  end
  held = false
  if pid and alive(pid) then
    return false, pid
  end
  if pid or uv.fs_stat(path) then
    uv.fs_unlink(path) -- stale, or unreadable
  end
  vim.fn.mkdir(vim.fs.dirname(path), 'p', tonumber('700', 8))
  if create(path) then
    held = true
    on_exit()
    return true
  end
  -- Another Neovim took it in between.
  pid = read_pid(path)
  return pid == me, pid
end

--- Give the lock up, if this Neovim holds it.
function M.release()
  if held and read_pid(M.path()) == uv.os_getpid() then
    uv.fs_unlink(M.path())
  end
  held = false
end

return M
