-- Saved file briefs and explanations: one JSON file per source artifact under
-- Neovim's state directory, never inside a repository (FR-010). Writes
-- re-read the current file, merge by identity and replace it atomically.
-- Feature 002 section summaries (`summaries`) are kept unchanged but unread.
local registry = require('specforge.registry')
local uv = vim.uv

local M = {}

M.SCHEMA_VERSION = 1
local NAME = '^(%x+)%.json$'

function M.dir()
  return vim.fn.stdpath('state') .. '/specforge/reader/v1'
end

function M.file(project, path)
  return M.dir() .. '/' .. vim.fn.sha256(project .. '\0' .. path) .. '.json'
end

--- ISO 8601 local time with offset.
function M.now()
  local z = os.date('%z')
  return os.date('%Y-%m-%dT%H:%M:%S') .. z:sub(1, 3) .. ':' .. z:sub(4, 5)
end

local function empty(project, path)
  return { schema_version = M.SCHEMA_VERSION, project = project, path = path, summaries = {}, explanations = {} }
end

local function list_of(v)
  if v == nil or v == vim.NIL then
    return {}
  end
  if type(v) ~= 'table' then
    return nil
  end
  return v
end

--- Parse file content. Returns record or nil, reason.
local function parse(data)
  local ok, rec = pcall(vim.json.decode, data, { luanil = { object = true, array = true } })
  if not ok or type(rec) ~= 'table' then
    return nil, 'not valid JSON'
  end
  if rec.schema_version ~= M.SCHEMA_VERSION then
    return nil, 'unsupported schema version ' .. tostring(rec.schema_version)
  end
  if type(rec.project) ~= 'string' or type(rec.path) ~= 'string' then
    return nil, 'missing project or path'
  end
  rec.summaries = list_of(rec.summaries)
  rec.explanations = list_of(rec.explanations)
  if not rec.summaries or not rec.explanations then
    return nil, 'summaries and explanations must be lists'
  end
  if rec.brief == vim.NIL then
    rec.brief = nil
  end
  if rec.brief ~= nil and type(rec.brief) ~= 'table' then
    return nil, 'brief must be an object'
  end
  return rec
end

--- Load an artifact record. A missing file is an empty record.
local function load(file, project, path)
  if not uv.fs_stat(file) then
    return empty(project, path)
  end
  local data, err = registry.read_all(file)
  if not data then
    return nil, 'unreadable: ' .. tostring(err)
  end
  local rec, perr = parse(data)
  if not rec then
    return nil, perr
  end
  return rec
end

local function write_atomic(file, rec)
  local dir = M.dir()
  local ok, err = registry.ensure_dir(dir)
  if not ok then
    return nil, 'Cannot create reader store folder: ' .. tostring(err)
  end
  local tmp = string.format('%s/.%s.tmp.%d.%d', dir, vim.fs.basename(file), uv.os_getpid(), uv.hrtime())
  local body = vim.json.encode(rec) .. '\n'
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
  local fd, oerr = uv.fs_open(tmp, flags, tonumber('644', 8))
  if not fd then
    return nil, 'Cannot write reader store: ' .. tostring(oerr)
  end
  local written, werr = uv.fs_write(fd, body, 0)
  local synced = written and uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not written or not synced then
    uv.fs_unlink(tmp)
    return nil, 'Cannot write reader store: ' .. tostring(werr)
  end
  local renamed, rerr = uv.fs_rename(tmp, file)
  if not renamed then
    uv.fs_unlink(tmp)
    return nil, 'Cannot publish reader store: ' .. tostring(rerr)
  end
  return true
end

---------------------------------------------------------------------------
-- Identities
---------------------------------------------------------------------------

local function explanation_group(e)
  return table.concat({ e.heading_path, tostring(e.occurrence), e.origin, e.selection, e.language }, '\0')
end

local function explanation_key(e)
  return explanation_group(e) .. '\0' .. e.sentence_hash
end

--- Insert entry into list, replacing an entry with the same key unless the
--- stored one is newer.
local function upsert(list, entry, key)
  local k = key(entry)
  for i, e in ipairs(list) do
    if type(e) == 'table' and pcall(key, e) and key(e) == k then
      if (e.generated_at or '') > (entry.generated_at or '') then
        return
      end
      list[i] = entry
      return
    end
  end
  list[#list + 1] = entry
end

---------------------------------------------------------------------------
-- Artifact handle
---------------------------------------------------------------------------

local Artifact = {}
Artifact.__index = Artifact

--- Handle for one source artifact (canonical project, relative path).
function M.artifact(project, path)
  return setmetatable({ project = project, path = path, file = M.file(project, path) }, Artifact)
end

function Artifact:load()
  local rec, err = load(self.file, self.project, self.path)
  if not rec then
    return nil, string.format('Saved results for %s are unreadable (%s); file left in place: %s', self.path, err,
      self.file)
  end
  return rec
end

M.LOCK_WAIT_MS = 1000
M.LOCK_STALE_S = 10

--- Short exclusive lock around read-merge-write, so concurrent editor
--- sessions cannot interleave between re-reading and renaming. A lock older
--- than LOCK_STALE_S (a crashed session) is broken.
local function with_lock(file, fn)
  local ok, err = registry.ensure_dir(M.dir())
  if not ok then
    return nil, 'Cannot create reader store folder: ' .. tostring(err)
  end
  local lock = file .. '.lock'
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_EXCL)
  local deadline = uv.hrtime() + M.LOCK_WAIT_MS * 1e6
  while true do
    local fd = uv.fs_open(lock, flags, tonumber('644', 8))
    if fd then
      uv.fs_close(fd)
      break
    end
    local st = uv.fs_stat(lock)
    if st and os.time() - st.mtime.sec > M.LOCK_STALE_S then
      uv.fs_unlink(lock)
    elseif uv.hrtime() > deadline then
      return nil, 'Saved results are locked by another editor session: ' .. lock
    else
      uv.sleep(5)
    end
  end
  local ok_call, res, res_err = pcall(fn)
  uv.fs_unlink(lock)
  if not ok_call then
    return nil, 'Internal error while saving: ' .. tostring(res)
  end
  return res, res_err
end

--- Read-merge-write: apply mutate(rec) to the current file and replace it.
function Artifact:update(mutate)
  return with_lock(self.file, function()
    local rec, err = self:load()
    if not rec then
      return nil, err
    end
    mutate(rec)
    return write_atomic(self.file, rec)
  end)
end

local function items_ok(list)
  if list == nil then
    return true
  end
  if type(list) ~= 'table' then
    return false
  end
  for _, it in ipairs(list) do
    if type(it) ~= 'table' or type(it.text) ~= 'string' or (it.refs ~= nil and type(it.refs) ~= 'table') then
      return false
    end
    for _, r in ipairs(it.refs or {}) do
      if type(r) ~= 'table' then
        return false
      end
    end
  end
  return true
end

--- A stored brief has the shape the brief window renders.
local function brief_ok(e)
  return type(e.what_it_is) == 'string' and items_ok(e.decisions) and items_ok(e.open_items)
end

--- File brief: returns state ('saved'|'outdated'|'missing'), entry, error,
--- note. Outdated when the stored brief was derived from another file hash.
--- A malformed stored brief is ignored with a note, so gS can replace it.
function Artifact:get_brief(file_hash)
  local rec, err = self:load()
  if not rec then
    return 'missing', nil, err
  end
  local e = rec.brief
  if type(e) ~= 'table' then
    return 'missing'
  end
  if not brief_ok(e) then
    return 'missing', nil, nil, 'The saved brief was malformed and was ignored.'
  end
  return e.file_hash == file_hash and 'saved' or 'outdated', e
end

--- Save a brief, keeping the stored one only if it is newer.
function Artifact:put_brief(entry)
  return self:update(function(rec)
    if type(rec.brief) == 'table' and (rec.brief.generated_at or '') > (entry.generated_at or '') then
      return
    end
    rec.brief = entry
  end)
end

--- Returns state ('saved'|'outdated'|'missing'), entry, error.
--- `current` optionally maps the hash of every sentence now in the section
--- to its text. Without an exact match, the most recent entry for the same
--- section, origin, selection and language whose sentence no longer exists
--- is returned as outdated (FR-008). The caller shows it with the sentence it
--- was made for, so no guess is made about which new sentence it became. An
--- entry saved with a section snapshot is never offered for a sentence that
--- already existed, unchanged, when it was saved.
function Artifact:get_explanation(heading_path, occurrence, origin, selection, language, sentence_hash, current)
  local rec, err = self:load()
  if not rec then
    return 'missing', nil, err
  end
  local probe = { heading_path = heading_path, occurrence = occurrence, origin = origin, selection = selection,
    language = language }
  local group = explanation_group(probe)
  local stale
  for _, e in ipairs(rec.explanations) do
    if type(e) == 'table' and e.kind ~= 'passage' and pcall(explanation_group, e) and explanation_group(e) == group then
      if e.sentence_hash == sentence_hash then
        return 'saved', e
      end
      local gone = not (current and current[e.sentence_hash])
      local existed = false
      for _, h in ipairs(type(e.section_units) == 'table' and e.section_units or {}) do
        if h == sentence_hash then
          existed = true
        end
      end
      if gone and not existed then
        if not stale or (e.generated_at or '') > (stale.generated_at or '') then
          stale = e
        end
      end
    end
  end
  if stale then
    return 'outdated', stale
  end
  return 'missing'
end

--- Passage explanation (Feature 009, data-model.md): returns state
--- ('saved'|'outdated'|'missing'), entry, error. `sentence_hash` is the
--- passage identity hash; `current` maps the hash of every unit now in the
--- section to its text. Outdated: the newest same-group passage with another
--- identity hash, one of whose sentences is no longer in the section.
function Artifact:get_passage(heading_path, occurrence, origin, selection, language, sentence_hash, current)
  local rec, err = self:load()
  if not rec then
    return 'missing', nil, err
  end
  local group = explanation_group({ heading_path = heading_path, occurrence = occurrence, origin = origin,
    selection = selection, language = language })
  local stale
  for _, e in ipairs(rec.explanations) do
    if type(e) == 'table' and e.kind == 'passage' and pcall(explanation_group, e) and explanation_group(e) == group then
      if e.sentence_hash == sentence_hash then
        return 'saved', e
      end
      local gone = false
      for _, h in ipairs(type(e.sentence_hashes) == 'table' and e.sentence_hashes or {}) do
        if not (current and current[h]) then
          gone = true
        end
      end
      if gone and (not stale or (e.generated_at or '') > (stale.generated_at or '')) then
        stale = e
      end
    end
  end
  if stale then
    return 'outdated', stale
  end
  return 'missing'
end

--- Save an explanation. `replaces` is an optional sentence hash of an
--- outdated entry in the same group that this result supersedes.
function Artifact:put_explanation(entry, replaces)
  return self:update(function(rec)
    if replaces and replaces ~= entry.sentence_hash then
      local old = vim.tbl_extend('force', entry, { sentence_hash = replaces })
      local k = explanation_key(old)
      for i = #rec.explanations, 1, -1 do
        local e = rec.explanations[i]
        if pcall(explanation_key, e) and explanation_key(e) == k then
          table.remove(rec.explanations, i)
        end
      end
    end
    upsert(rec.explanations, entry, explanation_key)
  end)
end

---------------------------------------------------------------------------
-- Vocabulary index
---------------------------------------------------------------------------

--- Every saved explanation in `language` across all artifacts. Returns
--- entries (each with project and path) and errors {file, error}.
function M.all_explanations(language)
  local entries, errors = {}, {}
  local req = uv.fs_scandir(M.dir())
  if not req then
    return entries, errors
  end
  local names = {}
  while true do
    local name, typ = uv.fs_scandir_next(req)
    if not name then
      break
    end
    if name:match(NAME) and typ == 'file' then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local file = M.dir() .. '/' .. name
    local data, err = registry.read_all(file)
    local rec
    if data then
      rec, err = parse(data)
    end
    if not rec then
      errors[#errors + 1] = { file = file, error = tostring(err) }
    else
      for _, e in ipairs(rec.explanations) do
        if type(e) == 'table' and e.kind ~= 'passage' and e.language == language and type(e.selection) == 'string' then
          local copy = vim.deepcopy(e)
          copy.project, copy.path = rec.project, rec.path
          entries[#entries + 1] = copy
        end
      end
    end
  end
  return entries, errors
end

return M
