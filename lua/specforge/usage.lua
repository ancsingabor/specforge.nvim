-- SpecForge's internal token counter (Feature 013; data-model.md, research
-- R3, R5–R8). One JSON Lines file, stdpath('state')/specforge/usage/
-- v1.jsonl, gets one record per provider call that started a process:
-- start time, project (main checkout or null), kind, outcome and up to four
-- token counts. An absent count is unknown, never zero. No prompt, artifact
-- or model text is ever stored. Records are only appended; clearing deletes
-- the whole file after a typed confirmation.
-- Also the read-only usage view (specforge://usage) and the dashboard
-- header's summary (M.header_line).
local uv = vim.uv

local M = {}

local DIR_MODE = 448 -- 0700
local FILE_MODE = 384 -- 0600
local MAX_COUNT = 2 ^ 53

M.KINDS = { 'brief', 'word', 'passage', 'judge' }
M.OUTCOMES = { 'succeeded', 'timed out', 'failed', 'cancelled' }
M.FIELDS = { 'in', 'out', 'cr', 'cw' }
M.NO_PROJECT = '' -- by_project key of calls with no project
M.HEADER = "SpecForge model calls: SpecForge's own calls only (brief, explanations, judge), not coding agents"
-- Feature 019 (FR-015): the hint line, from ui.VIEW_KEYS.
M.KEYS_LINE = require('specforge.ui').hint_text(require('specforge.ui').VIEW_KEYS.Usage)
M.EMPTY = 'No SpecForge model calls have been recorded yet.'

local KIND_SET, OUTCOME_SET = {}, {}
for _, k in ipairs(M.KINDS) do
  KIND_SET[k] = true
end
for _, o in ipairs(M.OUTCOMES) do
  OUTCOME_SET[o] = true
end

--- Called (scheduled) after a record is appended or the file is cleared;
--- the dashboard sets it while it is open.
M.on_change = nil

local function notify_change()
  if M.on_change then
    vim.schedule(function()
      if M.on_change then
        pcall(M.on_change)
      end
    end)
  end
end

local function valid_count(v)
  return type(v) == 'number' and v == v and v >= 0 and v <= MAX_COUNT and math.floor(v) == v
end

---------------------------------------------------------------------------
-- The file
---------------------------------------------------------------------------

--- The usage file's path, without creating anything.
function M.path()
  return vim.fn.stdpath('state') .. '/specforge/usage/v1.jsonl'
end

--- The usage file's path; its folder is created with mode 0700 when missing.
function M.file()
  local path = M.path()
  local dir = vim.fs.dirname(path)
  if not uv.fs_stat(dir) then
    -- Another Neovim may create the same folders at the same moment (Review 1 L1):
    -- "already exists" is success, so only a folder still missing is an error.
    local ok, err = pcall(vim.fn.mkdir, dir, 'p', DIR_MODE)
    if not ok and not uv.fs_stat(dir) then
      error(err, 0)
    end
  end
  return path
end

--- One record as a JSON line, fields in a fixed order; unknown counts left out.
function M.encode(rec)
  local parts = {
    '"v":1',
    string.format('"t":%d', rec.t),
    '"project":' .. (type(rec.project) == 'string' and vim.json.encode(rec.project) or 'null'),
    '"kind":' .. vim.json.encode(rec.kind),
    '"outcome":' .. vim.json.encode(rec.outcome),
  }
  for _, f in ipairs(M.FIELDS) do
    if valid_count(rec[f]) then
      parts[#parts + 1] = string.format('"%s":%d', f, rec[f])
    end
  end
  return '{' .. table.concat(parts, ',') .. '}'
end

--- Append one record {t, project, kind, outcome, in, out, cr, cw} with a
--- single O_APPEND write (FR-013). Returns true, or false and a reason;
--- never raises.
function M.append(rec)
  local ok, res, err = pcall(function()
    if type(rec) ~= 'table' or not KIND_SET[rec.kind] or not OUTCOME_SET[rec.outcome] then
      return false, 'invalid usage record'
    end
    if type(rec.t) ~= 'number' or math.floor(rec.t) ~= rec.t then
      return false, 'invalid usage record time'
    end
    local line = M.encode(rec) .. '\n'
    local path = M.file()
    local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_APPEND, uv.constants.O_CREAT)
    local fd, oerr = uv.fs_open(path, flags, FILE_MODE)
    if not fd then
      return false, tostring(oerr)
    end
    local n, werr = uv.fs_write(fd, line, -1)
    uv.fs_close(fd)
    if not n then
      return false, tostring(werr)
    end
    return true
  end)
  if not ok then
    return false, tostring(res)
  end
  if res then
    notify_change()
  end
  return res, err
end

---------------------------------------------------------------------------
-- Reading (R5): incremental, from the last offset
---------------------------------------------------------------------------

local cache

function M.reset_cache()
  cache = { offset = 0, records = {}, unreadable = 0, error = nil, ino = nil }
end
M.reset_cache()

--- A decoded line as a record, or nil when it is unreadable.
local function to_record(line)
  local ok, obj = pcall(vim.json.decode, line)
  if not ok or type(obj) ~= 'table' or vim.islist(obj) and next(obj) ~= nil then
    return nil
  end
  if obj.v ~= 1 or type(obj.t) ~= 'number' or math.floor(obj.t) ~= obj.t then
    return nil
  end
  if not KIND_SET[obj.kind] or not OUTCOME_SET[obj.outcome] then
    return nil
  end
  if type(obj.project) ~= 'string' and obj.project ~= vim.NIL then
    return nil
  end
  local r = { t = obj.t, project = type(obj.project) == 'string' and obj.project or nil, kind = obj.kind,
    outcome = obj.outcome }
  for _, f in ipairs(M.FIELDS) do
    if valid_count(obj[f]) then
      r[f] = obj[f]
    end
  end
  return r
end
M._to_record = to_record

--- The cache {offset, records, unreadable, error}, updated with the lines
--- appended since the last read. Never raises.
function M.read()
  local ok, err = pcall(function()
    local path = M.path()
    local st = uv.fs_stat(path)
    if not st then
      M.reset_cache()
      return
    end
    if st.size < cache.offset or (cache.ino and st.ino ~= cache.ino) then
      M.reset_cache()
    end
    cache.ino = st.ino
    if st.size == cache.offset then
      cache.error = nil
      return
    end
    local fd, oerr = uv.fs_open(path, 'r', 0)
    if not fd then
      cache.error = tostring(oerr)
      return
    end
    local data, rerr = uv.fs_read(fd, st.size - cache.offset, cache.offset)
    uv.fs_close(fd)
    if not data then
      cache.error = tostring(rerr)
      return
    end
    cache.error = nil
    local last = data:match('.*()\n')
    if not last then
      return -- no complete line yet
    end
    local records = cache.records
    for line in data:sub(1, last):gmatch('([^\n]*)\n') do
      if line ~= '' then
        local r = to_record(line)
        if r then
          records[#records + 1] = r
        else
          cache.unreadable = cache.unreadable + 1
        end
      end
    end
    cache.offset = cache.offset + last
  end)
  if not ok then
    cache.error = tostring(err)
  end
  return cache
end

---------------------------------------------------------------------------
-- Totals (data-model.md: usage totals)
---------------------------------------------------------------------------

local function new_group()
  local g = { calls = 0, by_outcome = {}, unknown = 0 }
  for _, o in ipairs(M.OUTCOMES) do
    g.by_outcome[o] = 0
  end
  for _, f in ipairs(M.FIELDS) do
    g[f], g['n_' .. f] = 0, 0
  end
  return g
end

local function add(g, r)
  g.calls = g.calls + 1
  g.by_outcome[r.outcome] = g.by_outcome[r.outcome] + 1
  local unknown = false
  for _, f in ipairs(M.FIELDS) do
    if r[f] then
      g[f] = g[f] + r[f]
      g['n_' .. f] = g['n_' .. f] + 1
    else
      unknown = true
    end
  end
  if unknown then
    g.unknown = g.unknown + 1
  end
end

local function new_period()
  local p = new_group()
  p.by_kind, p.by_project = {}, {}
  return p
end

local function add_period(p, r)
  add(p, r)
  p.by_kind[r.kind] = p.by_kind[r.kind] or new_group()
  add(p.by_kind[r.kind], r)
  local key = r.project or M.NO_PROJECT
  p.by_project[key] = p.by_project[key] or new_group()
  add(p.by_project[key], r)
end

--- Local midnight of the day of `now`, `days_back` days earlier (FR-015).
function M.midnight(now, days_back)
  local d = os.date('*t', now)
  return os.time({ year = d.year, month = d.month, day = d.day - (days_back or 0), hour = 0, min = 0, sec = 0 })
end

--- {today, week, all}: each a group with by_kind and by_project (keyed by
--- the project path, M.NO_PROJECT for none). Days are counted by start time.
function M.totals(records, now)
  now = now or os.time()
  local today0, week0 = M.midnight(now, 0), M.midnight(now, 6)
  local t = { today = new_period(), week = new_period(), all = new_period(), today0 = today0, week0 = week0 }
  for _, r in ipairs(records or {}) do
    add_period(t.all, r)
    if r.t >= week0 then
      add_period(t.week, r)
    end
    if r.t >= today0 then
      add_period(t.today, r)
    end
    if not t.first or r.t < t.first then
      t.first = r.t
    end
  end
  return t
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------

local function group_digits(n)
  local s = string.format('%d', n)
  local sign, digits = s:match('^(-?)(%d+)$')
  digits = digits:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  if digits:sub(1, 1) == ',' then
    digits = digits:sub(2)
  end
  return sign .. digits
end
M.group_digits = group_digits

--- A token figure: '—' when no call in the group reported it (n == 0),
--- otherwise the sum with comma grouping (SC-003).
function M.fmt_count(sum, n)
  if not n or n == 0 then
    return '—'
  end
  return group_digits(sum)
end

--- The dashboard header line (contracts/usage-view.md); 'unavailable' when
--- reading or totalling fails.
function M.header_line(now)
  local ok, line = pcall(function()
    local c = M.read()
    if c.error then
      return nil
    end
    local g = M.totals(c.records, now or os.time()).today
    if g.calls == 0 then
      return 'SpecForge model calls today: none'
    end
    local s = string.format('SpecForge model calls today: %s · in %s · out %s', group_digits(g.calls),
      M.fmt_count(g['in'], g.n_in), M.fmt_count(g.out, g.n_out))
    if g.unknown > 0 then
      s = s .. string.format(' · %s with unknown tokens', group_digits(g.unknown))
    end
    return s
  end)
  if not ok or not line then
    return 'SpecForge model calls today: unavailable'
  end
  return line
end

---------------------------------------------------------------------------
-- The view (R6, contracts/usage-view.md)
---------------------------------------------------------------------------

local V = { buf = nil }

local function view_open()
  return V.buf ~= nil and vim.api.nvim_buf_is_valid(V.buf)
end

--- Display names: the folder name, or the full path when two projects
--- share one.
local function project_names(keys)
  local count, names = {}, {}
  for _, k in ipairs(keys) do
    if k ~= M.NO_PROJECT then
      local base = vim.fs.basename(k)
      count[base] = (count[base] or 0) + 1
    end
  end
  for _, k in ipairs(keys) do
    if k == M.NO_PROJECT then
      names[k] = 'no project'
    else
      local base = vim.fs.basename(k)
      names[k] = count[base] > 1 and k or base
    end
  end
  return names
end

local COLS = { 'calls', 'in', 'out', 'cache read', 'cache write', 'unknown' }

local function table_lines(title, rows)
  -- rows: { {label, group}, … }
  local cells = { { title } }
  for i, c in ipairs(COLS) do
    cells[1][i + 1] = c
  end
  for _, r in ipairs(rows) do
    local g = r[2]
    cells[#cells + 1] = {
      '  ' .. r[1], group_digits(g.calls), M.fmt_count(g['in'], g.n_in), M.fmt_count(g.out, g.n_out),
      M.fmt_count(g.cr, g.n_cr), M.fmt_count(g.cw, g.n_cw), group_digits(g.unknown),
    }
  end
  local widths = {}
  for _, row in ipairs(cells) do
    for i, c in ipairs(row) do
      widths[i] = math.max(widths[i] or 0, vim.fn.strdisplaywidth(c))
    end
  end
  local out = {}
  for _, row in ipairs(cells) do
    local parts = {}
    for i, c in ipairs(row) do
      local pad = string.rep(' ', widths[i] - vim.fn.strdisplaywidth(c))
      if i == 1 then
        parts[i] = c .. pad
      else
        parts[i] = pad .. c
      end
    end
    out[#out + 1] = '  ' .. (table.concat(parts, '  '):gsub('%s+$', ''))
  end
  return out
end

local function period_lines(title, p)
  local lines = { title }
  if p.calls == 0 then
    lines[#lines + 1] = '  no calls'
    return lines
  end
  local o = p.by_outcome
  lines[#lines + 1] = string.format('  calls %s (%s succeeded, %s timed out, %s failed, %s cancelled)',
    group_digits(p.calls), group_digits(o.succeeded), group_digits(o['timed out']), group_digits(o.failed),
    group_digits(o.cancelled))
  local tokens = string.format('  tokens  in %s · out %s · cache read %s · cache write %s',
    M.fmt_count(p['in'], p.n_in), M.fmt_count(p.out, p.n_out), M.fmt_count(p.cr, p.n_cr), M.fmt_count(p.cw, p.n_cw))
  if p.unknown > 0 then
    tokens = tokens .. string.format(' · unknown: %s %s', group_digits(p.unknown), p.unknown == 1 and 'call' or 'calls')
  end
  lines[#lines + 1] = tokens
  local kinds = {}
  for _, k in ipairs(M.KINDS) do
    if p.by_kind[k] then
      kinds[#kinds + 1] = { k, p.by_kind[k] }
    end
  end
  vim.list_extend(lines, table_lines('by kind', kinds))
  local keys = vim.tbl_keys(p.by_project)
  local names = project_names(keys)
  table.sort(keys, function(a, b)
    if (a == M.NO_PROJECT) ~= (b == M.NO_PROJECT) then
      return b == M.NO_PROJECT
    end
    if names[a] ~= names[b] then
      return names[a] < names[b]
    end
    return a < b
  end)
  local projects = {}
  for _, k in ipairs(keys) do
    projects[#projects + 1] = { names[k], p.by_project[k] }
  end
  vim.list_extend(lines, table_lines('by project', projects))
  return lines
end

--- The view's lines for the current cache (pure apart from the read).
--- The view's lines and (Feature 019) marks, at `width` (default: no limit).
--- Each period is a part under its own separator.
function M.lines(now, width)
  local ui = require('specforge.ui')
  now = now or os.time()
  width = width or 120
  local c = M.read()
  local marks = {}
  local lines = { M.HEADER }
  local kl, km = ui.keys(ui.VIEW_KEYS.Usage, width)
  ui.shift(km, #lines, marks)
  vim.list_extend(lines, kl)
  lines[#lines + 1] = ''
  if c.error then
    lines[#lines + 1] = 'Usage records could not be read: ' .. c.error
    lines[#lines + 1] = ''
  end
  if #c.records == 0 then
    if not c.error then
      lines[#lines + 1] = M.EMPTY
    end
  else
    local t = M.totals(c.records, now)
    local day = function(x)
      return os.date('%Y-%m-%d', x)
    end
    local function period(title, p)
      local pl = period_lines(title, p)
      ui.section(lines, marks, pl[1], width, { top = lines[#lines] == '' })
      vim.list_extend(lines, vim.list_slice(pl, 2))
    end
    period(string.format('Today  (%s)', day(t.today0)), t.today)
    period(string.format('Last 7 days  (%s – %s)', day(t.week0), day(t.today0)), t.week)
    period(string.format('All time  (since %s)', day(t.first)), t.all)
  end
  if c.unreadable > 0 then
    lines[#lines + 1] = ''
    lines[#lines + 1] = string.format('%s records could not be read and are not counted.', group_digits(c.unreadable))
  end
  return lines, marks
end

function M.render()
  if not view_open() then
    return
  end
  local win = vim.fn.bufwinid(V.buf)
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  local ok, lines, marks = pcall(M.lines, nil, width)
  if not ok then
    lines, marks = { M.HEADER, M.KEYS_LINE, '', 'Usage records could not be read: ' .. tostring(lines) }, {}
  end
  vim.bo[V.buf].modifiable = true
  vim.api.nvim_buf_set_lines(V.buf, 0, -1, false, lines)
  require('specforge.ui').apply(V.buf, marks)
  vim.bo[V.buf].modifiable = false
  vim.bo[V.buf].modified = false
end

function M.close_view()
  if view_open() then
    pcall(vim.api.nvim_buf_delete, V.buf, { force = true })
  end
  V.buf = nil
end

--- C: delete every record after the typed word `clear` (R8). on_done(true)
--- when the file was deleted, false otherwise.
function M.clear(on_done)
  local n = #M.read().records
  local prompt = string.format('Delete all %s usage records? This cannot be undone. Type clear: ', group_digits(n))
  vim.ui.input({ prompt = prompt }, function(answer)
    if answer ~= 'clear' then
      vim.notify('SpecForge: Usage records kept.', vim.log.levels.INFO)
      if on_done then
        on_done(false)
      end
      return
    end
    local ok, err = os.remove(M.path())
    if not ok and uv.fs_stat(M.path()) then
      vim.notify('SpecForge: Usage records could not be deleted: ' .. tostring(err), vim.log.levels.ERROR)
      if on_done then
        on_done(false)
      end
      return
    end
    M.reset_cache()
    M.render()
    notify_change()
    vim.notify('SpecForge: Usage records deleted.', vim.log.levels.INFO)
    if on_done then
      on_done(true)
    end
  end)
end

--- Open (or focus) the usage view below the current window, like the audit
--- view. Returns the buffer.
function M.open()
  if view_open() then
    local win = vim.fn.bufwinid(V.buf)
    if win == -1 then
      win = vim.api.nvim_open_win(V.buf, true, { split = 'below', win = 0 })
    end
    vim.api.nvim_set_current_win(win)
    M.render()
    return V.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://usage')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('r', M.render, 'Re-read the usage records')
  map('C', function() M.clear() end, 'Clear all usage records')
  map('q', M.close_view, 'Close the usage view')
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
  local win = vim.api.nvim_open_win(buf, true, { split = 'below', win = 0 })
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', list = false }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
  require('specforge.ui').view_window(win)
  require('specforge.ui').on_resize(buf, M.render) -- Feature 019 (R6)
  M.render()
  return buf
end

M._view = V

return M
