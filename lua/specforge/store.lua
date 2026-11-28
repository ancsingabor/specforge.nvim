-- Saved summaries and explanations: one JSON file per source artifact under
-- Neovim's state directory, never inside a repository (FR-010). Writes
-- re-read the current file, merge by identity and replace it atomically.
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

local function summary_key(e)
  return e.heading_path .. '\0' .. tostring(e.occurrence)
end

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

--- Returns state ('saved'|'outdated'|'missing'), entry, error.
function Artifact:get_summary(heading_path, occurrence, text_hash)
  local rec, err = self:load()
  if not rec then
    return 'missing', nil, err
  end
  for _, e in ipairs(rec.summaries) do
    if e.heading_path == heading_path and e.occurrence == occurrence then
      return e.text_hash == text_hash and 'saved' or 'outdated', e
    end
  end
  return 'missing'
end

local function words(s)
  local set, n = {}, 0
  for w in s:lower():gmatch('[%w\128-\255]+') do
    if not set[w] then
      set[w], n = true, n + 1
    end
  end
  return set, n
end

--- Jaccard similarity of the word sets of two sentences.
local function similarity(a, b)
  local wa, na = words(a)
  local wb, nb = words(b)
  local both = 0
  for w in pairs(wa) do
    if wb[w] then
      both = both + 1
    end
  end
  local union = na + nb - both
  return union == 0 and 0 or both / union
end
M._similarity = similarity

--- Is `sentence_hash` the current sentence that the stale entry `e` was
--- made for before it changed? `current` maps the hash of every current
--- sentence in the section to its text.
--- With a section snapshot (`section_units`, saved since e6d327e): a
--- sentence that existed unchanged then is never the one, and the entry is
--- offered only when the looked-up sentence is the single new sentence that
--- contains the selection. Anything ambiguous returns false, so the reader
--- asks again rather than showing another sentence's result.
--- Without a snapshot (older entries): the most similar sentence wins.
local function became(e, sentence_hash, current, selection)
  if type(e.section_units) == 'table' then
    local before = {}
    for _, h in ipairs(e.section_units) do
      before[h] = true
    end
    if before[sentence_hash] then
      return false
    end
    local sel = selection:lower()
    local candidates = 0
    for h, t in pairs(current) do
      if type(t) == 'string' and not before[h] and t:lower():find(sel, 1, true) then
        if h ~= sentence_hash then
          return false -- another new sentence holds the selection: ambiguous
        end
        candidates = candidates + 1
      end
    end
    return candidates == 1
  end
  local best, best_score = nil, -1
  for h, t in pairs(current) do
    if type(t) == 'string' then
      local score = similarity(e.sentence or '', t)
      if score > best_score or (score == best_score and h == sentence_hash) then
        best, best_score = h, score
      end
    end
  end
  return best == nil or best == sentence_hash
end

--- Returns state ('saved'|'outdated'|'missing'), entry, error. `current`
--- optionally maps the hash of every sentence that still exists in the
--- section to its text. An entry whose sentence still exists belongs to that
--- sentence, and an entry whose sentence changed is outdated only for the
--- sentence it became (see `became`), never for a different one (FR-008).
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
    if pcall(explanation_group, e) and explanation_group(e) == group then
      if e.sentence_hash == sentence_hash then
        return 'saved', e
      end
      if not (current and current[e.sentence_hash])
        and (not current or became(e, sentence_hash, current, selection)) then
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

function Artifact:put_summary(entry)
  return self:update(function(rec)
    upsert(rec.summaries, entry, summary_key)
  end)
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
        if type(e) == 'table' and e.language == language and type(e.selection) == 'string' then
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
