-- Vocabulary list: every saved explanation in the current helper language,
-- across all projects, grouped by word or phrase (FR-012). Built from local
-- files only, so it works offline.
local store = require('specforge.store')
local languages = require('specforge.languages')
local text = require('specforge.text')

local M = {}

local S = {
  buf = nil,
  language = nil,
  groups = {},
  rows = {}, -- line -> entry (every line of an entry)
  heads = {}, -- line -> true (first line of each entry, for j/k)
  item_errors = {}, -- entry id -> message
  errors = {},
}
M._state = S

local function entry_id(e)
  return table.concat({ e.project, e.path, e.heading_path, tostring(e.occurrence), e.origin, e.selection,
    e.sentence_hash }, '\0')
end

local function is_open()
  return S.buf ~= nil and vim.api.nvim_buf_is_valid(S.buf)
end

--- Group entries by selection without regard to case, alphabetically.
function M.build_groups(entries)
  local by = {}
  for _, e in ipairs(entries) do
    local key = vim.trim(e.selection):lower()
    by[key] = by[key] or { key = key, label = e.selection, entries = {} }
    table.insert(by[key].entries, e)
  end
  local groups = vim.tbl_values(by)
  table.sort(groups, function(a, b)
    return a.key < b.key
  end)
  for _, g in ipairs(groups) do
    table.sort(g.entries, function(a, b)
      return (a.generated_at or '') < (b.generated_at or '')
    end)
  end
  return groups
end

local function render()
  if not is_open() then
    return
  end
  local lines, rows, heads = {}, {}, {}
  local function add(l, entry, head)
    lines[#lines + 1] = l
    rows[#lines] = entry
    if head then
      heads[#lines] = true
    end
  end
  add(string.format('SpecForge vocabulary — %s (%s) · derived explanations, read-only',
    languages.name(S.language) or S.language, S.language))
  -- Feature 019 (FR-015): the hint line from ui.VIEW_KEYS.
  local ui = require('specforge.ui')
  local win = vim.fn.bufwinid(S.buf)
  local kl, km = ui.keys(ui.VIEW_KEYS.Vocabulary, win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns)
  local marks = ui.shift(km, #lines)
  for _, l in ipairs(kl) do
    add(l)
  end
  add('')
  if #S.groups == 0 then
    local t, tm = ui.with_keys('No saved explanations in this language yet. On a word in a spec or plan',
      { { 'K', 'explain' } })
    add(t)
    for _, m in ipairs(tm) do
      marks[#marks + 1] = { line = #lines - 1, col_start = m[1], col_end = m[2], group = m[3] }
    end
  end
  for _, g in ipairs(S.groups) do
    add(g.label)
    for _, e in ipairs(g.entries) do
      local reader_undetermined = require('specforge.reader').UNDETERMINED
      if e.undetermined then
        add('  • ' .. (reader_undetermined[e.language] or reader_undetermined.en), e, true)
      else
        add('  • ' .. e.equivalent .. ' — ' .. e.meaning, e, true)
      end
      add('    “' .. (e.sentence or '') .. '”', e)
      add(string.format('    %s · %s · %s%s', vim.fs.basename(e.project), e.path, (e.generated_at or ''):sub(1, 10),
        e.origin == 'brief' and ' · from a brief' or e.origin == 'summary' and ' · from a summary' or ''), e)
      local err = S.item_errors[entry_id(e)]
      if err then
        add('    ! ' .. err, e)
      end
    end
    add('')
  end
  if #S.errors > 0 then
    add('Unreadable saved results (left in place):')
    for _, er in ipairs(S.errors) do
      add('  ' .. er.file .. ': ' .. er.error)
    end
  end
  vim.bo[S.buf].modifiable = true
  vim.api.nvim_buf_set_lines(S.buf, 0, -1, false, lines)
  ui.apply(S.buf, marks)
  vim.bo[S.buf].modifiable = false
  vim.bo[S.buf].modified = false
  S.rows, S.heads = rows, heads
end
M._render = render

local function move(delta)
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(win)[1]
  local last = vim.api.nvim_buf_line_count(S.buf)
  for _ = 1, vim.v.count1 do
    local probe = cur + delta
    while probe >= 1 and probe <= last and not S.heads[probe] do
      probe = probe + delta
    end
    if probe < 1 or probe > last then
      break
    end
    cur = probe
  end
  vim.api.nvim_win_set_cursor(win, { cur, 0 })
end
M._move = move

--- Find the line to open for an entry, or nil and an item-level reason.
local function locator(e)
  return function(lines)
    local secs = text.sections(lines)
    local sec = text.find_section(secs, e.heading_path, e.occurrence)
    if e.origin == 'brief' then
      return 1
    end
    if e.origin == 'summary' then
      if sec then
        return sec.range[1]
      end
      return nil, 'Section no longer present in ' .. e.path .. ': ' .. e.heading_path
    end
    local function find_in(first, last)
      for _, u in ipairs(text.unit_spans(lines, first, last)) do
        if text.sha256(u.text) == e.sentence_hash then
          return u.start[1]
        end
      end
    end
    local row = sec and find_in(sec.range[1], sec.range[2]) or find_in(1, #lines)
    if row then
      return row
    end
    return nil, 'Sentence changed or no longer present in ' .. e.path
  end
end

--- Open the entry under the cursor. on_done(ok, err) for tests.
function M.activate(on_done)
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return
  end
  local e = S.rows[vim.api.nvim_win_get_cursor(win)[1]]
  if not e then
    if on_done then
      on_done(false, 'no entry')
    end
    return
  end
  local id = entry_id(e)
  require('specforge.dashboard').open_source(e.project, e.path, { locate = locator(e), from_win = win },
    function(shown, err)
      if shown then
        S.item_errors[id] = nil
      else
        S.item_errors[id] = 'Source unavailable or changed: ' .. tostring(err)
      end
      render()
      if on_done then
        on_done(shown ~= nil, err, shown)
      end
    end)
end

function M.close()
  if is_open() then
    vim.api.nvim_buf_delete(S.buf, { force = true })
  end
end

--- Reload entries for the current helper language and render.
function M.reload()
  S.language = languages.current()
  local entries, errors = store.all_explanations(S.language)
  S.groups, S.errors = M.build_groups(entries), errors
  render()
end

local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge-vocabulary'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://vocabulary')
  local function map(lhs, fn)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  map('j', function() move(1) end)
  map('k', function() move(-1) end)
  map('<CR>', function() M.activate() end)
  map('q', M.close)
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      S.buf, S.rows, S.heads, S.item_errors = nil, {}, {}, {}
    end,
  })
  return buf
end

--- Open (or focus and reload) the vocabulary list in the current window.
function M.open()
  if not is_open() then
    S.buf = create_buffer()
  end
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    -- A split, so the dashboard (a wipe-on-hide buffer) stays open.
    win = vim.api.nvim_open_win(S.buf, true, { split = 'below', win = 0 })
  else
    vim.api.nvim_set_current_win(win)
  end
  vim.w[win].specforge_aux = true
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', wrap = true, linebreak = true }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
  M.reload()
  local first
  for lnum in pairs(S.heads) do
    first = (not first or lnum < first) and lnum or first
  end
  if first then
    vim.api.nvim_win_set_cursor(win, { first, 0 })
  end
  return S.buf
end

return M
