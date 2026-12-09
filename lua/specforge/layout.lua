-- Feature 010 (research R4, data model "Layout cache"): where each
-- registered folder last sat in a repository, so that a worktree removed
-- outside SpecForge (its folder gone, and possibly Git's record too) is
-- still shown under its project. One file outside every checkout:
--   stdpath('state')/specforge/layout/v1.json
--   { "schema_version": 1, "entries": { "<path>": { common_dir, main_checkout, branch? } } }
-- It holds paths and branch names only. It is display data: a missing,
-- invalid or unwritable file only changes where a missing folder is shown.
local uv = vim.uv
local registry = require('specforge.registry')

local M = {}

M.SCHEMA_VERSION = 1
M.MAX_BYTES = 256 * 1024

local last -- the encoded entries last loaded or written

function M.file()
  return vim.fn.stdpath('state') .. '/specforge/layout/v1.json'
end

local function valid_entry(e)
  return type(e) == 'table' and type(e.common_dir) == 'string' and type(e.main_checkout) == 'string'
    and (e.branch == nil or type(e.branch) == 'string')
end

--- Entries as JSON with sorted keys, so equal content encodes equally.
local function encode(entries)
  local keys = vim.tbl_keys(entries)
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    local e = entries[k]
    parts[#parts + 1] = vim.json.encode(k) .. ':' .. vim.json.encode({
      common_dir = e.common_dir, main_checkout = e.main_checkout, branch = e.branch,
    })
  end
  return '{' .. table.concat(parts, ',') .. '}'
end

--- The cached entries (path -> entry), or {} when the file is missing,
--- too large, unparsable or of another schema. Never raises.
function M.load()
  last = nil
  local path = M.file()
  local st = uv.fs_stat(path)
  if not st or st.type ~= 'file' or st.size > M.MAX_BYTES then
    return {}
  end
  local fd = uv.fs_open(path, 'r', 0)
  if not fd then
    return {}
  end
  local data = uv.fs_read(fd, M.MAX_BYTES, 0)
  uv.fs_close(fd)
  local ok, obj = pcall(vim.json.decode, data or '')
  if not ok or type(obj) ~= 'table' or obj.schema_version ~= M.SCHEMA_VERSION or type(obj.entries) ~= 'table' then
    return {}
  end
  local out = {}
  for k, e in pairs(obj.entries) do
    if type(k) ~= 'string' or not valid_entry(e) then
      return {}
    end
    out[k] = { common_dir = e.common_dir, main_checkout = e.main_checkout, branch = e.branch }
  end
  last = encode(out)
  return out
end

--- Drop entries whose path is not in `registered` (a set), then write the
--- result atomically when it differs from the last load or write.
--- Returns true, or nil and the reason.
function M.update(entries, registered)
  for k in pairs(entries) do
    if not registered[k] then
      entries[k] = nil
    end
  end
  local encoded = encode(entries)
  if encoded == last then
    return true
  end
  local path = M.file()
  local dir = vim.fs.dirname(path)
  local ok, err = registry.ensure_dir(dir)
  if not ok then
    return nil, 'Cannot create layout folder: ' .. tostring(err)
  end
  local tmp = string.format('%s/.v1.json.tmp.%d.%d', dir, uv.os_getpid(), uv.hrtime())
  local body = '{"schema_version":' .. M.SCHEMA_VERSION .. ',"entries":' .. encoded .. '}\n'
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
  local fd, oerr = uv.fs_open(tmp, flags, tonumber('644', 8))
  if not fd then
    return nil, 'Cannot write layout cache: ' .. tostring(oerr)
  end
  local written, werr = uv.fs_write(fd, body, 0)
  local synced = written and uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not written or not synced then
    uv.fs_unlink(tmp)
    return nil, 'Cannot write layout cache: ' .. tostring(werr)
  end
  local renamed, rerr = uv.fs_rename(tmp, path)
  if not renamed then
    uv.fs_unlink(tmp)
    return nil, 'Cannot publish layout cache: ' .. tostring(rerr)
  end
  last = encoded
  return true
end

return M
