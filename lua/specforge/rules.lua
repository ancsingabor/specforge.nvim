-- Reply rules (Feature 007 amendment, specs/007-waiting-agents/contracts/
-- rules.md; research R16, R19). A rule pairs a kind of question, which the
-- judge sees, with the developer's own reply, which the judge never sees
-- and which is the only text ever sent automatically. Two lists: a shared
-- one for every project and one per project (its main checkout, so every
-- worktree shares it). Files live in the user's state folder, never in a
-- repository, and every change writes a `rule` audit record first.
-- Also the learning flow (save a rule after a reply) and the rules view
-- (specforge://rules, R on the dashboard).
-- Feature 018 (specs/018-judge-and-rules-correctness/contracts/rules.md):
-- every change is signalled to listeners (own writes at once, other
-- Neovims' writes through a watch on the rules folder), so waiting items
-- are judged again; the starter rule S1 is marked built-in, offers
-- "Disable instead" on delete and can be restored with S; saving warns
-- about overlapping rules; the kind is never prefilled with the question.
local uv = vim.uv
local audit = require('specforge.audit')
local agents = require('specforge.agents')

local M = {}

M.MAX_KIND = 200
M.MAX_REPLY = 500
M.STARTER = {
  id = 'S1',
  kind = 'asks only whether to continue with the planned work (the next task, the tests); never a destructive or '
    .. 'out-of-plan step',
  reply = 'Yes, continue with the next task in tasks.md.',
  plan = true,
  enabled = true,
  made = { by = 'starter' },
}
-- Words that make a rule "risky": saving or editing one asks again (R19).
M.RISKY = { 'push', 'delete', 'remove', 'drop', 'reset', 'force', 'overwrite', 'deploy', 'release', 'migrate',
  'production', 'credential', 'secret' }

local DIR_MODE = 448 -- 0700
local FILE_MODE = 384 -- 0600

local R = {
  warned = {}, -- file -> true: its "not valid" notice was shown
  listeners = {}, -- Feature 018: fn(list_key, info), called after every change
  sigs = {}, -- file -> {size, sec, nsec, hash} of the content last seen
  keys = {}, -- file -> list key, remembered for a deleted file
  watch = nil, -- {handle, timer} of the rules folder watch
}
M._state = R
M.WATCH_MS = 200

--- Tests only: forget the once-per-session notices, the signatures and the
--- watch (the inbox's listener stays; inbox.stop() removes it).
function M._reset()
  R.warned, R.sigs, R.keys, R.watch_missed = {}, {}, {}, nil
  M.unwatch()
end

---------------------------------------------------------------------------
-- Files
---------------------------------------------------------------------------

function M.dir()
  local dir = vim.fn.stdpath('state') .. '/specforge/rules'
  if not uv.fs_stat(dir) then
    vim.fn.mkdir(dir, 'p', DIR_MODE)
  end
  return dir
end

local function canonical(path)
  local p = uv.fs_realpath(path) or path
  return (p:gsub('(.)/$', '%1'))
end

--- The list key of a project: its canonical main checkout (or checkout).
function M.key_for(main)
  if type(main) ~= 'string' or main == '' then
    return nil
  end
  return canonical(main)
end

--- The file of a list: 'shared' or a main checkout path.
function M.file(list_key)
  if list_key == 'shared' then
    return M.dir() .. '/shared.json'
  end
  return M.dir() .. '/' .. vim.fn.sha256(canonical(list_key)) .. '.json'
end

---------------------------------------------------------------------------
-- Validation (pure Lua character counts)
---------------------------------------------------------------------------

local function nchars(s)
  local _, n = s:gsub('[^\128-\191]', '')
  return n
end

--- One line of 1–max characters with no control character.
local function line_ok(s, max)
  return type(s) == 'string' and s ~= '' and vim.trim(s) ~= '' and nchars(s) <= max and not s:find('%c')
    and not s:find('\194[\128-\159]') and not s:find('\226\128[\168\169]')
end

--- Why a kind or reply is not valid, or nil.
function M.check_text(field, s)
  if field == 'kind' and not line_ok(s, M.MAX_KIND) then
    return 'the kind must be one line of 1–200 characters'
  elseif field == 'reply' and not line_ok(s, M.MAX_REPLY) then
    return 'the reply must be one line of 1–500 characters with no control character'
  end
end

local function validate(data, shared)
  if type(data) ~= 'table' then
    return 'not a JSON object'
  end
  if data.v ~= 1 then
    return 'v must be 1'
  end
  if type(data.rules) ~= 'table' or (next(data.rules) ~= nil and not vim.islist(data.rules)) then
    return 'rules must be a list'
  end
  local pattern = shared and '^S(%d+)$' or '^P(%d+)$'
  local seen, top = {}, 0
  for i, r in ipairs(data.rules) do
    if type(r) ~= 'table' then
      return 'rule ' .. i .. ' is not an object'
    end
    local n = type(r.id) == 'string' and r.id:match(pattern)
    if not n then
      return 'rule ' .. i .. ' has an invalid id'
    end
    if seen[r.id] then
      return 'the id ' .. r.id .. ' is used twice'
    end
    seen[r.id], top = true, math.max(top, tonumber(n))
    local why = M.check_text('kind', r.kind) or M.check_text('reply', r.reply)
    if why then
      return r.id .. ': ' .. why
    end
    if type(r.plan) ~= 'boolean' or type(r.enabled) ~= 'boolean' then
      return r.id .. ': plan and enabled must be true or false'
    end
  end
  if type(data.next) ~= 'number' or data.next ~= math.floor(data.next) or data.next <= top then
    return 'next must be an integer greater than every rule number'
  end
end

local function warn(file, why)
  if R.warned[file] then
    return
  end
  R.warned[file] = true
  vim.notify('SpecForge: Rules: ' .. file .. ' is not valid (' .. why .. '); its rules are not used.',
    vim.log.levels.WARN)
end

--- Read and validate one list. Returns data ({v, project, next, rules}),
--- or {rules = {}, error = why} for an unreadable or invalid file.
function M.read(list_key)
  local shared = list_key == 'shared'
  local file = M.file(list_key)
  local f = io.open(file, 'rb')
  if not f then
    if uv.fs_stat(file) then
      warn(file, 'unreadable')
      return { rules = {}, error = 'unreadable', file = file }
    end
    if shared then
      return { v = 1, project = 'shared', next = 2, rules = { vim.deepcopy(M.STARTER) }, file = file }
    end
    return { v = 1, project = list_key, next = 1, rules = {}, file = file }
  end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  local why = not ok and 'not JSON' or validate(data, shared)
  if why then
    warn(file, why)
    return { rules = {}, error = why, file = file }
  end
  data.file = file
  return data
end

--- Write a list atomically: a temporary file, fsync, rename.
local function write(list_key, data)
  local file = M.file(list_key)
  local out = { v = 1, project = list_key == 'shared' and 'shared' or canonical(list_key), next = data.next,
    rules = data.rules }
  local ok, text = pcall(vim.json.encode, out)
  if not ok then
    return nil, 'cannot encode the rules'
  end
  local tmp = file .. '.tmp'
  local fd, err = uv.fs_open(tmp, bit.bor(uv.constants.O_WRONLY, uv.constants.O_CREAT, uv.constants.O_TRUNC),
    FILE_MODE)
  if not fd then
    return nil, tostring(err)
  end
  local n, werr = uv.fs_write(fd, text .. '\n', 0)
  local synced, serr = uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not n or not synced then
    os.remove(tmp)
    return nil, tostring(werr or serr)
  end
  uv.fs_chmod(tmp, FILE_MODE)
  local renamed, rerr = uv.fs_rename(tmp, file)
  if not renamed then
    os.remove(tmp)
    return nil, tostring(rerr)
  end
  return true
end

---------------------------------------------------------------------------
-- The store
---------------------------------------------------------------------------

local function public(r, list_key)
  return { id = r.id, kind = r.kind, reply = r.reply, plan = r.plan, enabled = r.enabled, made = r.made,
    changed = r.changed, list = list_key }
end

--- Both lists of a project: {shared = {rules, error}, project = {rules,
--- error}} (the project list empty when `main` is unknown).
function M.lists(main)
  local key = M.key_for(main)
  local s = M.read('shared')
  local out = { shared = { rules = {}, error = s.error, file = s.file } }
  for _, r in ipairs(s.rules) do
    out.shared.rules[#out.shared.rules + 1] = public(r, 'shared')
  end
  out.project = { rules = {} }
  if key then
    local p = M.read(key)
    out.project.error, out.project.file = p.error, p.file
    for _, r in ipairs(p.rules) do
      out.project.rules[#out.project.rules + 1] = public(r, key)
    end
  end
  return out
end

--- The enabled rules of both lists, shared first.
function M.enabled(main)
  local l = M.lists(main)
  local out = {}
  for _, list in ipairs({ l.shared.rules, l.project.rules }) do
    for _, r in ipairs(list) do
      if r.enabled then
        out[#out + 1] = r
      end
    end
  end
  return out
end

--- One rule of either list (enabled or not), or nil.
function M.find(main, id)
  if type(id) ~= 'string' then
    return nil
  end
  local l = M.lists(main)
  for _, list in ipairs({ l.shared.rules, l.project.rules }) do
    for _, r in ipairs(list) do
      if r.id == id then
        return r
      end
    end
  end
end

local function stored_rule(r)
  if not r then
    return vim.NIL
  end
  return { id = r.id, kind = audit.mask(r.kind), reply = audit.mask(r.reply), plan = r.plan, enabled = r.enabled }
end

--- The `rule` audit record, written before the file changes.
local function record(list_key, action, before, after)
  local rec = { id = audit.new_id(), type = 'rule', action = action,
    list = list_key == 'shared' and 'shared' or canonical(list_key),
    project = list_key == 'shared' and vim.NIL or canonical(list_key),
    before = stored_rule(before), after = stored_rule(after) }
  local ok, err
  if list_key == 'shared' then
    ok, err = audit.append_shared(rec)
  else
    ok, err = audit.append(canonical(list_key), rec)
  end
  return ok, err, rec.id
end

---------------------------------------------------------------------------
-- Change signal (Feature 018, research R3)
---------------------------------------------------------------------------

--- Register fn(list_key, info) for every rules change; info = {rule_record
--- = the `rule` audit record id or nil, source = 'local' | 'watch'}.
--- Returns a function that removes it.
function M.on_change(fn)
  local entry = { fn = fn }
  R.listeners[#R.listeners + 1] = entry
  return function()
    for i, e in ipairs(R.listeners) do
      if e == entry then
        table.remove(R.listeners, i)
        return
      end
    end
  end
end

local function signal(list_key, info)
  for _, e in ipairs(vim.list_slice(R.listeners)) do
    pcall(e.fn, list_key, info)
  end
end

--- The signature of a rules file, or nil when it does not exist.
local function sig_of(file)
  local st = uv.fs_stat(file)
  local f = st and io.open(file, 'rb')
  if not f then
    return nil
  end
  local content = f:read('*a')
  f:close()
  return { size = st.size, sec = st.mtime.sec, nsec = st.mtime.nsec, hash = vim.fn.sha256(content) }
end

--- After a successful write of our own: the signature is current (so the
--- watch does not report it again), then the listeners hear of it.
local function written(list_key, rule_record)
  local key = list_key == 'shared' and 'shared' or canonical(list_key)
  local file = M.file(list_key)
  R.sigs[file], R.keys[file] = sig_of(file), key
  signal(key, { rule_record = rule_record, source = 'local' })
end

--- The list key a rules file names in its `project` field, or nil.
local function key_of_file(file)
  if vim.fs.basename(file) == 'shared.json' then
    return 'shared'
  end
  local f = io.open(file, 'rb')
  if not f then
    return R.keys[file]
  end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(vim.json.decode, text)
  if ok and type(data) == 'table' and type(data.project) == 'string' and data.project ~= '' then
    return data.project == 'shared' and 'shared' or data.project
  end
  return R.keys[file]
end

--- Compare every rules file with its signature and signal the changed
--- ones (written by another Neovim, or by hand).
function M._scan()
  local dir = vim.fn.stdpath('state') .. '/specforge/rules'
  local seen = {}
  if uv.fs_stat(dir) then
    for name, typ in vim.fs.dir(dir) do
      if typ == 'file' and name:match('%.json$') then
        local file = dir .. '/' .. name
        seen[file] = true
        local sig = sig_of(file)
        local old = R.sigs[file]
        if sig and not (old and old.hash == sig.hash) then
          R.sigs[file] = sig
          local key = key_of_file(file)
          if key then
            R.keys[file] = key
            signal(key, { rule_record = nil, source = 'watch' })
          end
        end
      end
    end
  end
  for file in pairs(vim.deepcopy(R.sigs)) do
    if not seen[file] then
      R.sigs[file] = nil
      if R.keys[file] then
        signal(R.keys[file], { rule_record = nil, source = 'watch' })
      end
    end
  end
end

--- Watch the rules folder (started with the inbox watcher; as 016's
--- registry watch, with a 200 ms debounce). Idempotent: the inbox calls it
--- on every update. A missing folder is not created (watching writes
--- nothing); the watch starts at a later call once the folder exists, and
--- every rules file found then counts as a change.
function M.watch()
  if R.watch then
    return
  end
  local dir = vim.fn.stdpath('state') .. '/specforge/rules'
  if not uv.fs_stat(dir) then
    R.watch_missed = true
    return
  end
  if R.watch_missed then
    R.watch_missed = nil
    M._scan()
  else
    for name, typ in vim.fs.dir(dir) do
      if typ == 'file' and name:match('%.json$') then
        local file = dir .. '/' .. name
        R.sigs[file] = R.sigs[file] or sig_of(file)
        R.keys[file] = R.keys[file] or key_of_file(file)
      end
    end
  end
  local handle, timer = uv.new_fs_event(), uv.new_timer()
  if not handle or not timer then
    return
  end
  local w = { handle = handle, timer = timer }
  R.watch = w
  handle:start(dir, {}, function(err)
    if err or R.watch ~= w or timer:is_closing() then
      return
    end
    timer:stop()
    timer:start(M.WATCH_MS, 0, function()
      vim.schedule(function()
        if R.watch == w then
          M._scan()
        end
      end)
    end)
  end)
end

function M.unwatch()
  local w = R.watch
  R.watch = nil
  if w then
    for _, h in ipairs({ w.handle, w.timer }) do
      if not h:is_closing() then
        pcall(h.stop, h)
        h:close()
      end
    end
  end
end

local function now()
  return os.date('!%Y-%m-%dT%H:%M:%SZ')
end

local function load_for_change(list_key)
  if list_key ~= 'shared' and not M.key_for(list_key) then
    return nil, 'no project to save into'
  end
  local data = M.read(list_key)
  if data.error then
    return nil, 'fix or delete ' .. data.file .. ' first'
  end
  return data
end

--- Save a new rule. Returns the rule, or nil and why.
function M.save(list_key, t)
  local data, err = load_for_change(list_key)
  if not data then
    return nil, err
  end
  local why = M.check_text('kind', t.kind) or M.check_text('reply', t.reply)
  if why then
    return nil, why
  end
  local rule = { id = (list_key == 'shared' and 'S' or 'P') .. data.next, kind = t.kind, reply = t.reply,
    plan = t.plan == true, enabled = true, made = { time = now(), by = 'developer' } }
  local ok, aerr, rid = record(list_key, 'save', nil, rule)
  if not ok then
    return nil, 'could not write the audit trail (' .. tostring(aerr) .. ')'
  end
  data.rules[#data.rules + 1] = rule
  data.next = data.next + 1
  local wrote, werr = write(list_key, data)
  if not wrote then
    return nil, werr
  end
  written(list_key, rid)
  return public(rule, list_key == 'shared' and 'shared' or canonical(list_key))
end

--- Change kind, reply, plan or enabled of one rule. Returns the rule, or
--- nil and why.
function M.update(list_key, id, changes)
  local data, err = load_for_change(list_key)
  if not data then
    return nil, err
  end
  local idx
  for i, r in ipairs(data.rules) do
    if r.id == id then
      idx = i
    end
  end
  if not idx then
    return nil, 'no rule ' .. tostring(id)
  end
  local before = data.rules[idx]
  local after = vim.deepcopy(before)
  local only_enabled = true
  for k, v in pairs(changes) do
    if k == 'kind' or k == 'reply' then
      local why = M.check_text(k, v)
      if why then
        return nil, why
      end
      only_enabled = false
    elseif k == 'plan' or k == 'enabled' then
      if type(v) ~= 'boolean' then
        return nil, k .. ' must be true or false'
      end
      only_enabled = only_enabled and k == 'enabled'
    else
      return nil, 'unknown field ' .. tostring(k)
    end
    after[k] = v
  end
  after.changed = now()
  local action = only_enabled and (after.enabled and 'enable' or 'disable') or 'edit'
  local ok, aerr, rid = record(list_key, action, before, after)
  if not ok then
    return nil, 'could not write the audit trail (' .. tostring(aerr) .. ')'
  end
  data.rules[idx] = after
  local wrote, werr = write(list_key, data)
  if not wrote then
    return nil, werr
  end
  written(list_key, rid)
  return public(after, list_key == 'shared' and 'shared' or canonical(list_key))
end

--- Delete one rule (its ID is never reused). Returns true, or nil and why.
function M.delete(list_key, id)
  local data, err = load_for_change(list_key)
  if not data then
    return nil, err
  end
  local idx
  for i, r in ipairs(data.rules) do
    if r.id == id then
      idx = i
    end
  end
  if not idx then
    return nil, 'no rule ' .. tostring(id)
  end
  local ok, aerr, rid = record(list_key, 'delete', data.rules[idx], nil)
  if not ok then
    return nil, 'could not write the audit trail (' .. tostring(aerr) .. ')'
  end
  table.remove(data.rules, idx)
  local wrote, werr = write(list_key, data)
  if not wrote then
    return nil, werr
  end
  written(list_key, rid)
  return true
end

--- Feature 018 (R6): the built-in starter rule: S1 of the shared list,
--- made by the starter (an edited S1 keeps `made`, so it stays built-in).
function M.is_builtin(r)
  return type(r) == 'table' and r.id == 'S1' and (r.list == nil or r.list == 'shared') and type(r.made) == 'table'
    and r.made.by == 'starter'
end

--- Feature 018 (R6, FR-018): put S1 back at the top of the shared list
--- when no S1 is there. Returns true, or nil and 'present', or nil and why.
--- Never overwrites: an S1 in any state (disabled, edited) is kept.
function M.restore_starter()
  local data, err = load_for_change('shared')
  if not data then
    return nil, err
  end
  for _, r in ipairs(data.rules) do
    if r.id == 'S1' then
      return nil, 'present'
    end
  end
  local rule = vim.deepcopy(M.STARTER)
  rule.made = { time = now(), by = 'starter' }
  local ok, aerr, rid = record('shared', 'restore', nil, rule)
  if not ok then
    return nil, 'could not write the audit trail (' .. tostring(aerr) .. ')'
  end
  table.insert(data.rules, 1, rule)
  local wrote, werr = write('shared', data)
  if not wrote then
    return nil, werr
  end
  written('shared', rid)
  return true
end

---------------------------------------------------------------------------
-- Learning (T061, contracts/rules.md#learning)
---------------------------------------------------------------------------

--- Whether a kind or reply names a risky step (whole words, any case).
function M.risky(...)
  for _, s in ipairs({ ... }) do
    local low = tostring(s or ''):lower()
    for _, w in ipairs(M.RISKY) do
      if low:find('%f[%a]' .. w .. '%f[%A]') then
        return true
      end
    end
  end
  return false
end

local function first_line(s, max)
  s = vim.split(tostring(s or ''), '\n', { plain = true })[1] or ''
  -- Cut without a mark, so the prefill is never longer than allowed (Review 1 S2).
  s = agents.sanitize(s, math.huge)
  if nchars(s) > max then
    s = vim.fn.strcharpart(s, 0, max)
  end
  return s
end

--- Confirm a risky rule (save or edit). cb(true) to go on.
local function confirm_risky(kind, reply, cb)
  if not M.risky(kind, reply) then
    return cb(true)
  end
  vim.ui.select({ 'Save', 'Cancel' }, { prompt = 'This rule names a risky step. Save anyway?' }, function(c)
    cb(c == 'Save')
  end)
end

local function say(text, level)
  vim.notify('SpecForge: ' .. text, level or vim.log.levels.INFO)
end

-- Feature 018 (R7): English filler words left out of the comparison.
-- Negations (not, no, never) are kept on purpose.
local FILLER = {}
for _, w in ipairs({ 'a', 'an', 'the', 'to', 'of', 'and', 'or', 'is', 'it', 'this', 'that', 'whether', 'only', 'for',
  'with', 'in', 'on', 'asks', 'ask', 'asking' }) do -- 018 Review 1 N2: most kinds start with "asks"
  FILLER[w] = true
end

local function words(s)
  local list, set = {}, {}
  for w in tostring(s or ''):lower():gmatch('[%w\128-\255]+') do
    if not FILLER[w] and not set[w] then
      set[w] = true
      list[#list + 1] = w
    end
  end
  return list, set
end

--- Feature 018 (R7, FR-022): the enabled rules of `list_key` (and of the
--- shared list, for a project list) that overlap a rule with this kind and
--- reply: at least 2 shared words making 60 % of the shorter kind, or the
--- same reply. `except_id` (in `list_key`) is left out. Pure, best-effort.
function M.overlaps(kind, reply, list_key, except_id)
  local a, aset = words(kind)
  local want = vim.trim(tostring(reply or '')):lower()
  local keys = { list_key }
  if list_key ~= 'shared' then
    keys[2] = 'shared'
  end
  local out = {}
  for _, key in ipairs(keys) do
    local data = M.read(key)
    for _, r in ipairs(data.rules) do
      if r.enabled and not (key == list_key and r.id == except_id) then
        local b, bset = words(r.kind)
        local n = 0
        for w in pairs(aset) do
          n = n + (bset[w] and 1 or 0)
        end
        local shorter = math.min(#a, #b)
        if (n >= 2 and shorter > 0 and n / shorter >= 0.6) or (want ~= '' and want == vim.trim(r.reply):lower()) then
          out[#out + 1] = public(r, key == 'shared' and 'shared' or canonical(key))
        end
      end
    end
  end
  return out
end

local function list_name(key)
  return key == 'shared' and 'shared' or vim.fs.basename(key)
end

--- Feature 018: show the new rule and every rule it overlaps in full, then
--- ask. cb(true) to go on.
local function confirm_overlap(kind, reply, list_key, except_id, cb)
  local over = M.overlaps(kind, reply, list_key, except_id)
  if #over == 0 then
    return cb(true)
  end
  local chunks = { { 'New rule (' .. list_name(list_key) .. '): ' .. kind .. ' → "' .. reply .. '"\n' } }
  local ids = {}
  for _, r in ipairs(over) do
    ids[#ids + 1] = r.id
    chunks[#chunks + 1] = { 'Overlaps ' .. r.id .. ' (' .. list_name(r.list) .. (M.is_builtin(r) and ', built-in' or '')
      .. '): ' .. r.kind .. ' → "' .. r.reply .. '"\n' }
  end
  vim.api.nvim_echo(chunks, true, {})
  vim.ui.select({ 'Save anyway', 'Cancel' }, { prompt = 'This rule overlaps ' .. table.concat(ids, ', ')
    .. '. Save anyway?' }, function(c)
    cb(c == 'Save anyway')
  end)
end
M._confirm_overlap = confirm_overlap

--- The save flow: kind, reply, "continues the plan", which list, and the
--- risky-step confirmation when needed. on_done(rule | nil).
function M.learn(main, t, on_done)
  t = t or {}
  on_done = on_done or function() end
  local function stop()
    on_done(nil)
  end
  -- Feature 018 (FR-020): never the question's text; with no suggested
  -- kind the field opens empty, with an example in its prompt.
  local default = t.kind and first_line(t.kind, M.MAX_KIND) or ''
  local kind_prompt = default == '' and 'Kind of question (e.g. asks whether to continue with the next task): '
    or 'Kind of question: '
  vim.ui.input({ prompt = kind_prompt, default = default }, function(kind)
    if kind == nil or vim.trim(kind) == '' then
      return stop()
    end
    local why = M.check_text('kind', kind)
    if why then
      say('Rule not saved: ' .. why .. '.', vim.log.levels.WARN)
      return stop()
    end
    vim.ui.input({ prompt = 'Reply: ', default = first_line(t.reply or '', M.MAX_REPLY) }, function(reply)
      if reply == nil or vim.trim(reply) == '' then
        return stop()
      end
      why = M.check_text('reply', reply)
      if why then
        say('Rule not saved: ' .. why .. '.', vim.log.levels.WARN)
        return stop()
      end
      vim.ui.select({ 'No', 'Yes' }, { prompt = 'Continues the plan (needs a next task)?' }, function(plan)
        if plan == nil then
          return stop()
        end
        local where = M.key_for(main) and { 'This project', 'All projects' } or { 'All projects' }
        -- Feature 018 (FR-013): say why only the shared list is offered.
        local to_prompt = M.key_for(main) and 'Save to:'
          or 'Save to (project unknown: only the shared list, used in every project):'
        vim.ui.select(where, { prompt = to_prompt }, function(to)
          if to == nil then
            return stop()
          end
          confirm_risky(kind, reply, function(go)
            if not go then
              return stop()
            end
            local list_key = to == 'This project' and M.key_for(main) or 'shared'
            confirm_overlap(kind, reply, list_key, nil, function(save)
              if not save then
                return stop()
              end
              local rule, err = M.save(list_key, { kind = kind, reply = reply, plan = plan == 'Yes' })
              if not rule then
                say('Rule not saved: ' .. tostring(err) .. '.', vim.log.levels.ERROR)
                return stop()
              end
              say('Rule ' .. rule.id .. ' saved: ' .. kind .. ' → ' .. reply)
              M._render()
              on_done(rule)
            end)
          end)
        end)
      end)
    end)
  end)
end

---------------------------------------------------------------------------
-- The rules view (T062, contracts/rules.md#rules-view)
---------------------------------------------------------------------------

local V = { buf = nil, rows = {} }
M._view = V

local function view_open()
  return V.buf ~= nil and vim.api.nvim_buf_is_valid(V.buf)
end

--- The main checkouts of the registered projects, sorted, without repeats.
local function project_lists()
  local dash = package.loaded['specforge.dashboard']
  local repos = dash and dash._state and dash._state.repos or {}
  local seen, out = {}, {}
  for _, e in ipairs((require('specforge.registry').list())) do
    local repo = repos[e.path]
    local main = type(repo) == 'table' and repo.main_checkout or e.path
    local key = M.key_for(main)
    if key and not seen[key] then
      seen[key] = true
      out[#out + 1] = key
    end
  end
  table.sort(out)
  return out
end

--- A rule's row and its marks {col_start, col_end, group} (Feature 019:
--- `S1 built-in` with the tag in SpecForgeBuiltin).
local function rule_line(r, list_key)
  local ui = require('specforge.ui')
  local id, im = ui.rule_ref(vim.tbl_extend('force', r, { list = list_key }), list_key)
  local head = '  '
  local marks = ui.cols(im, #head)
  local text = string.format('%s%s %s %s  %s → "%s"', head, id, r.enabled and '✓' or '✗', r.plan and 'plan' or '    ',
    r.kind, r.reply)
  return text, marks
end

local function render()
  if not view_open() then
    return
  end
  local ui = require('specforge.ui')
  local win = vim.fn.bufwinid(V.buf)
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  local lines = {
    'SpecForge rules — shared and per project (S = all projects, P = this project)',
  }
  local marks = {}
  local kl, km = ui.keys(ui.VIEW_KEYS.Rules, width)
  ui.shift(km, #lines, marks)
  vim.list_extend(lines, kl)
  local rows = {}
  local function add_rule(r, list_key)
    local text, rm = rule_line(r, list_key)
    lines[#lines + 1] = text
    rows[#lines] = { list = list_key, id = r.id }
    for _, m in ipairs(rm) do
      marks[#marks + 1] = { line = #lines - 1, col_start = m[1], col_end = m[2], group = m[3] }
    end
  end
  -- Feature 019 (FR-027): the built-in rules first, then the other shared
  -- rules, then each project's list, each under its own separator.
  local function section(title, list_key, pick)
    ui.section(lines, marks, title, width)
    local data = M.read(list_key)
    if data.error then
      lines[#lines + 1] = '  Rules: ' .. data.file .. ' is not valid (' .. data.error .. '); its rules are not used.'
      return
    end
    local n = 0
    for _, r in ipairs(data.rules) do
      if not pick or pick(r) then
        add_rule(r, list_key)
        n = n + 1
      end
    end
    if n == 0 then
      lines[#lines + 1] = '  (no rules)'
    end
  end
  local shared = M.read('shared')
  local has_builtin = false
  for _, r in ipairs(shared.rules or {}) do
    has_builtin = has_builtin or M.is_builtin(vim.tbl_extend('force', r, { list = 'shared' }))
  end
  if has_builtin and not shared.error then
    section('Built-in', 'shared', function(r)
      return M.is_builtin(vim.tbl_extend('force', r, { list = 'shared' }))
    end)
  end
  section('All projects', 'shared', function(r)
    return not M.is_builtin(vim.tbl_extend('force', r, { list = 'shared' }))
  end)
  for _, key in ipairs(project_lists()) do
    section(vim.fs.basename(key), key)
  end
  V.rows = rows
  local cursor = win ~= -1 and vim.api.nvim_win_get_cursor(win) or nil
  vim.bo[V.buf].modifiable = true
  vim.api.nvim_buf_set_lines(V.buf, 0, -1, false, lines)
  ui.apply(V.buf, marks)
  vim.bo[V.buf].modifiable = false
  vim.bo[V.buf].modified = false
  if cursor then
    pcall(vim.api.nvim_win_set_cursor, win, { math.min(cursor[1], #lines), 0 })
  end
end
M._render = render

--- The rule under the cursor: {list, id}, or nil.
local function current()
  local win = vim.fn.bufwinid(V.buf)
  if win == -1 then
    return nil
  end
  return V.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

local function apply(row, changes)
  local _, err = M.update(row.list, row.id, changes)
  if err then
    say('Rule ' .. row.id .. ' not changed: ' .. tostring(err) .. '.', vim.log.levels.WARN)
  end
  render()
end

local function find_in(row)
  for _, r in ipairs(M.read(row.list).rules) do
    if r.id == row.id then
      return r
    end
  end
end

--- e (field 'kind') or r (field 'reply'): edit the text of the rule under
--- the cursor, with the same validation and risky-step confirmation.
function M.edit_selected(field)
  local row = current()
  local r = row and find_in(row)
  if not r then
    return
  end
  local prompt = field == 'kind' and 'Kind of question: ' or 'Reply: '
  vim.ui.input({ prompt = prompt, default = r[field] }, function(text)
    if text == nil or text == '' or text == r[field] then
      return
    end
    local why = M.check_text(field, text)
    if why then
      return say('Rule ' .. row.id .. ' not changed: ' .. why .. '.', vim.log.levels.WARN)
    end
    local kind = field == 'kind' and text or r.kind
    local reply = field == 'reply' and text or r.reply
    confirm_risky(kind, reply, function(go)
      if not go then
        return
      end
      confirm_overlap(kind, reply, row.list, row.id, function(save)
        if save then
          apply(row, { [field] = text })
        end
      end)
    end)
  end)
end

--- c ('plan') or t ('enabled'): toggle.
function M.toggle_selected(field)
  local row = current()
  local r = row and find_in(row)
  if r then
    apply(row, { [field] = not r[field] })
  end
end

--- D: delete the rule under the cursor, after a confirmation.
function M.delete_selected()
  local row = current()
  if not row then
    return
  end
  local r = find_in(row)
  if row.list == 'shared' and r and M.is_builtin(r) then
    -- Feature 018 (FR-016): the starter rule offers to be turned off.
    return vim.ui.select({ 'Disable instead', 'Delete', 'Cancel' },
      { prompt = 'S1 is the built-in starter rule. Disable it instead?' }, function(c)
        if c == 'Disable instead' then
          return apply(row, { enabled = false })
        elseif c ~= 'Delete' then
          return
        end
        local ok, err = M.delete(row.list, row.id)
        if not ok then
          say('Rule ' .. row.id .. ' not deleted: ' .. tostring(err) .. '.', vim.log.levels.WARN)
        end
        render()
      end)
  end
  vim.ui.select({ 'Delete', 'Cancel' }, { prompt = 'Delete ' .. row.id .. '?' }, function(c)
    if c ~= 'Delete' then
      return
    end
    local ok, err = M.delete(row.list, row.id)
    if not ok then
      say('Rule ' .. row.id .. ' not deleted: ' .. tostring(err) .. '.', vim.log.levels.WARN)
    end
    render()
  end)
end

--- S: restore the starter rule (Feature 018, FR-018).
function M.restore_selected()
  local ok, err = M.restore_starter()
  if ok then
    say('S1 restored.')
  elseif err == 'present' then
    say('S1 is already present.')
  else
    say('Starter not restored: ' .. tostring(err) .. '.', vim.log.levels.WARN)
  end
  render()
end

function M.close_view()
  if view_open() then
    pcall(vim.api.nvim_buf_delete, V.buf, { force = true })
  end
  V.buf = nil
end

--- Open the rules view below `anchor_win` (the dashboard), or reuse it.
function M.open_view(anchor_win)
  if view_open() then
    local win = vim.fn.bufwinid(V.buf)
    if win == -1 then
      win = vim.api.nvim_open_win(V.buf, true, { split = 'below', win = anchor_win or -1 })
      vim.w[win].specforge_aux = true
      require('specforge.ui').view_window(win)
    end
    vim.api.nvim_set_current_win(win)
    render()
    return V.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://rules')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('e', function() M.edit_selected('kind') end, "Edit the rule's kind of question")
  map('r', function() M.edit_selected('reply') end, "Edit the rule's reply")
  map('c', function() M.toggle_selected('plan') end, 'Toggle "continues the plan"')
  map('t', function() M.toggle_selected('enabled') end, 'Turn the rule on or off')
  map('D', M.delete_selected, 'Delete the rule')
  map('S', M.restore_selected, 'Restore the starter rule S1')
  map('q', M.close_view, 'Close the rules view')
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      if V.buf == buf then
        V.buf = nil
      end
    end,
  })
  V.buf = buf
  local win = vim.api.nvim_open_win(buf, true, { split = 'below', win = anchor_win or -1 })
  vim.w[win].specforge_aux = true
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', list = false }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
  require('specforge.ui').view_window(win)
  require('specforge.ui').on_resize(buf, render) -- Feature 019 (R6)
  render()
  return buf
end

return M
