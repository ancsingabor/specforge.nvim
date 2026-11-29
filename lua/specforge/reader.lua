-- Semantic reader attached to the dashboard's read-only source view for a
-- feature's spec.md and plan.md: word tooltips (K, gK), section summaries
-- (gs, gS) and their request lifecycle. The source buffer is never changed
-- and opening never contacts the provider (FR-005, FR-008).
local text = require('specforge.text')
local store = require('specforge.store')
local languages = require('specforge.languages')
local fidelity = require('specforge.fidelity')
local uv = vim.uv

local M = {}

M.KEY_HINT = '  SpecForge reader: K explain · gK explain again · gs summary · gS regenerate'
M.SHORT_WORDS = 30
M.FLASH_MS = 1500
M.TEXT = {
  short = 'This section is already short.',
  no_ids = 'No requirement IDs in this section.',
  generating = 'Generating…',
  explaining = 'Explaining…',
  outdated_summary = 'outdated: section changed · gS to regenerate',
  outdated_explanation = 'outdated: explained for the earlier sentence “%s” · gK to explain again',
}
M.UNDETERMINED = {
  hu = 'A jelentés ebből a szövegkörnyezetből nem állapítható meg.',
  de = 'Die Bedeutung lässt sich aus diesem Zusammenhang nicht bestimmen.',
  en = 'The meaning cannot be determined from this context.',
  fr = 'Le sens ne peut pas être déterminé à partir de ce contexte.',
  es = 'El significado no se puede determinar a partir de este contexto.',
  it = 'Il significato non può essere determinato da questo contesto.',
}

local ns = vim.api.nvim_create_namespace('specforge_reader')
local flash_ns = vim.api.nvim_create_namespace('specforge_reader_flash')

M.views = {} -- source buffer -> view

local function provider()
  return require('specforge.provider')
end

--- Only a feature's spec.md and plan.md get the reader (FR-001).
function M.supported(rel)
  return type(rel) == 'string' and (rel:match('^specs/[^/]+/spec%.md$') ~= nil or rel:match('^specs/[^/]+/plan%.md$') ~= nil)
end

local function fmt_time(iso)
  if type(iso) ~= 'string' then
    return '?'
  end
  local d, t = iso:match('^(%d+%-%d+%-%d+)T(%d+:%d+)')
  return d and (d .. ' ' .. t) or iso
end
M._fmt_time = fmt_time

local function source_ok(view)
  local st = uv.fs_stat(view.path)
  if not st or st.type ~= 'file' then
    return false, 'source file is unavailable: ' .. view.path
  end
  if not uv.fs_access(view.path, 'R') then
    return false, 'source file is unreadable: ' .. view.path
  end
  return true
end

local function buf_lines(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

local function sorted_keys(t)
  local k = vim.tbl_keys(t)
  table.sort(k)
  return k
end

local function file_signature(st)
  return string.format('%d:%d:%d.%d:%d.%d', st.ino or 0, st.size, st.mtime.sec, st.mtime.nsec or 0,
    st.ctime.sec, st.ctime.nsec or 0)
end

--- Read a file as the buffer holds it: in the buffer's encoding, without a
--- byte-order mark or carriage returns of its file format.
local function read_as_buffer(buf, path)
  local ok, lines = pcall(vim.fn.readfile, path, 'b')
  if not ok then
    return nil
  end
  if lines[#lines] == '' then
    lines[#lines] = nil
  end
  if lines[1] then
    lines[1] = lines[1]:gsub('^\239\187\191', '')
  end
  if vim.bo[buf].fileformat == 'dos' then
    for i, l in ipairs(lines) do
      lines[i] = l:gsub('\r$', '')
    end
  end
  local fenc = vim.bo[buf].fileencoding
  if fenc ~= '' and fenc ~= 'utf-8' and fenc ~= 'utf8' then
    for i, l in ipairs(lines) do
      local conv = vim.iconv(l, fenc, 'utf-8')
      if conv == nil or conv == '' and l ~= '' then
        return nil
      end
      lines[i] = conv
    end
  end
  return lines
end

--- Bring an unmodified loaded buffer up to date with its file, so outdated
--- detection and jumps follow the file on disk even when it changed while
--- the editor kept focus (FR-008). A buffer with unsaved edits is left
--- alone. The file is compared in the buffer's own encoding and only when
--- its size or modification time changed. Returns true when the text changed.
function M.sync_buffer(buf, path)
  if not (vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf)) or vim.bo[buf].modified then
    return false
  end
  local st = uv.fs_stat(path)
  if not st or st.type ~= 'file' then
    return false
  end
  local sig = file_signature(st)
  if vim.b[buf].specforge_file_sig == sig then
    return false
  end
  local lines = read_as_buffer(buf, path)
  if not lines then
    return false
  end
  vim.b[buf].specforge_file_sig = sig
  if vim.deep_equal(lines, buf_lines(buf)) then
    return false
  end
  local modifiable, readonly = vim.bo[buf].modifiable, vim.bo[buf].readonly
  vim.bo[buf].readonly = false -- avoid W10 while the view is refreshed
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = modifiable
  vim.bo[buf].readonly = readonly
  vim.bo[buf].modified = false
  return true
end

local function source_win(view)
  local win = vim.fn.bufwinid(view.buf)
  return win ~= -1 and win or nil
end

local function aux_window(win)
  vim.w[win].specforge_aux = true
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0', wrap = true,
    linebreak = true, statuscolumn = '' }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
end

local function scratch(name, filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = filetype
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, name)
  return buf
end

local function set_lines(buf, lines)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

---------------------------------------------------------------------------
-- Selections
---------------------------------------------------------------------------

local CURLY = { '\226\128\152', '\226\128\153', '\226\128\156', '\226\128\157' }

local function is_word_byte(c)
  return c:match("[%w_%-'\128-\255]") ~= nil
end

--- The word containing byte column col (0-based). Returns text, s, e
--- (0-based, inclusive) or nil.
function M.word_at(line, col)
  if col >= #line or not is_word_byte(line:sub(col + 1, col + 1)) then
    return nil
  end
  local s, e = col + 1, col + 1
  while s > 1 and is_word_byte(line:sub(s - 1, s - 1)) do
    s = s - 1
  end
  while e < #line and is_word_byte(line:sub(e + 1, e + 1)) do
    e = e + 1
  end
  local changed = true
  while changed and s <= e do
    changed = false
    for _, q in ipairs(CURLY) do
      if line:sub(s, s + #q - 1) == q then
        s, changed = s + #q, true
      end
      if e - #q + 1 >= s and line:sub(e - #q + 1, e) == q then
        e, changed = e - #q, true
      end
    end
    local c = line:sub(s, s)
    if c == '-' or c == "'" then
      s, changed = s + 1, true
    end
    c = line:sub(e, e)
    if e >= s and (c == '-' or c == "'") then
      e, changed = e - 1, true
    end
  end
  if s > e then
    return nil
  end
  return line:sub(s, e), s - 1, e - 1
end

local function word_selection(buf, win)
  local cur = vim.api.nvim_win_get_cursor(win)
  local line = vim.api.nvim_buf_get_lines(buf, cur[1] - 1, cur[1], false)[1] or ''
  local word, s, e = M.word_at(line, cur[2])
  if not word then
    return nil, 'Empty selection: put the cursor on a word or select a phrase.'
  end
  return { text = word, start = { cur[1], s }, finish = { cur[1], e } }
end

--- Read the active visual selection and leave visual mode.
local function visual_selection(buf)
  local mode = vim.fn.mode()
  local a, b = vim.fn.getpos('v'), vim.fn.getpos('.')
  vim.cmd('normal! \27')
  if mode == 'V' then
    return nil, 'Linewise selections cannot be explained: select a word or phrase within one sentence.'
  end
  if mode == '\22' then
    return nil, 'Blockwise selections cannot be explained: select a word or phrase within one sentence.'
  end
  local s, e = { a[2], a[3] - 1 }, { b[2], b[3] - 1 }
  if s[1] > e[1] or (s[1] == e[1] and s[2] > e[2]) then
    s, e = e, s
  end
  local last = vim.api.nvim_buf_get_lines(buf, e[1] - 1, e[1], false)[1] or ''
  if e[2] >= #last then
    e[2] = math.max(#last - 1, 0)
  elseif #last > 0 then
    e[2] = e[2] + (vim.str_utf_end(last, e[2] + 1) or 0)
  end
  local first = vim.api.nvim_buf_get_lines(buf, s[1] - 1, s[1], false)[1] or ''
  if #first == 0 or (s[1] == e[1] and #last == 0) then
    return nil, 'Empty selection: select a word or phrase.'
  end
  local parts = vim.api.nvim_buf_get_text(buf, s[1] - 1, s[2], e[1] - 1, math.min(e[2] + 1, #last), {})
  local joined = text.squash(table.concat(parts, ' '))
  if joined == '' then
    return nil, 'Empty selection: select a word or phrase.'
  end
  return { text = joined, start = s, finish = e }
end

local function before_or_equal(x, y)
  return x[1] < y[1] or (x[1] == y[1] and x[2] <= y[2])
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------

local function close_tip(view)
  local tip = view.tip
  if not tip then
    return
  end
  view.tip = nil
  if tip.autocmd then
    pcall(vim.api.nvim_del_autocmd, tip.autocmd)
  end
  if tip.q_buf and tip.q_buf == view.buf then
    pcall(vim.keymap.del, 'n', 'q', { buffer = tip.q_buf })
  end
  if tip.win and vim.api.nvim_win_is_valid(tip.win) then
    pcall(vim.api.nvim_win_close, tip.win, true)
  end
end
M._close_tip = close_tip

local function wrap_height(lines, width)
  local h = 0
  for _, l in ipairs(lines) do
    h = h + math.max(1, math.ceil(vim.fn.strdisplaywidth(l) / width))
  end
  return h
end

local function tip_lines(model)
  local lines = {}
  if model.refused then
    return { 'Cannot explain: ' .. model.refused }
  end
  lines[#lines + 1] = model.selection
  local e = model.entry
  if e then
    if model.state == 'outdated' then
      lines[#lines + 1] = string.format(M.TEXT.outdated_explanation, e.sentence or '?')
    end
    if model.nosource then
      lines[#lines + 1] = 'no source: ' .. model.nosource
    end
    if e.undetermined then
      lines[#lines + 1] = M.UNDETERMINED[e.language] or M.UNDETERMINED.en
    else
      lines[#lines + 1] = 'Meaning in this sentence: ' .. e.meaning
      lines[#lines + 1] = 'Equivalent: ' .. e.equivalent
    end
    lines[#lines + 1] = string.format('derived · %s · %s', e.language, fmt_time(e.generated_at))
  elseif model.nosource then
    lines[#lines + 1] = 'No saved explanation; ' .. model.nosource
  end
  if model.pending then
    lines[#lines + 1] = M.TEXT.explaining
  end
  if model.error then
    lines[#lines + 1] = 'Error: ' .. model.error
  end
  if model.save_error then
    lines[#lines + 1] = 'Not saved: ' .. model.save_error
  end
  return lines
end
M._tip_lines = tip_lines

--- Show or update the tooltip. A tooltip closed in the meantime is not
--- reopened by a late result (token mismatch).
local function show_tip(view, model, token)
  if token and (not view.tip or view.tip.token ~= token) then
    return
  end
  local lines = tip_lines(model)
  local width = 20
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width, 72, math.max(20, vim.o.columns - 4))
  local height = wrap_height(lines, width)
  if token and view.tip.win and vim.api.nvim_win_is_valid(view.tip.win) then
    set_lines(view.tip.buf, lines)
    view.tip.lines = lines
    pcall(vim.api.nvim_win_set_config, view.tip.win, { width = width, height = height })
    return view.tip.token
  end
  close_tip(view)
  local anchor = vim.api.nvim_get_current_win()
  local anchor_buf = vim.api.nvim_win_get_buf(anchor)
  local buf = scratch('', 'specforge-tooltip')
  set_lines(buf, lines)
  local win = vim.api.nvim_open_win(buf, false, {
    relative = 'cursor', row = 1, col = 0, width = width, height = height, style = 'minimal', border = 'rounded',
    focusable = true, noautocmd = true,
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  local tok = uv.hrtime()
  local tip = { win = win, buf = buf, token = tok, anchor = anchor, lines = lines,
    pos = vim.api.nvim_win_get_cursor(anchor) }
  view.tip = tip
  vim.keymap.set('n', 'q', function()
    close_tip(view)
  end, { buffer = buf, nowait = true, silent = true })
  if anchor_buf == view.buf then
    tip.q_buf = view.buf
    vim.keymap.set('n', 'q', function()
      close_tip(view)
    end, { buffer = view.buf, nowait = true, silent = true, desc = 'Close SpecForge tooltip' })
  end
  tip.autocmd = vim.api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'BufLeave', 'WinLeave' }, {
    buffer = anchor_buf,
    callback = function(ev)
      if view.tip ~= tip then
        return true
      end
      if ev.event == 'BufLeave' or ev.event == 'WinLeave' then
        close_tip(view)
        return true
      end
      if vim.api.nvim_get_current_win() == anchor and not vim.deep_equal(vim.api.nvim_win_get_cursor(anchor), tip.pos) then
        close_tip(view)
        return true
      end
    end,
  })
  return tok
end
M._show_tip = show_tip

---------------------------------------------------------------------------
-- Explanations (US1, US3, US4)
---------------------------------------------------------------------------

local function refuse(view, reason)
  show_tip(view, { refused = reason })
end

--- Explain with a resolved context:
--- { origin, heading_path, occurrence, section_text, selection, sentence,
---   sentence_hash, current } and opts { force }.
function M.explain_ctx(view, ctx, opts)
  opts = opts or {}
  local code, name = languages.current()
  local art = store.artifact(view.project, view.relpath)
  local state, entry, err = art:get_explanation(ctx.heading_path, ctx.occurrence, ctx.origin, ctx.selection, code,
    ctx.sentence_hash, ctx.current)
  local model = { selection = ctx.selection, entry = entry, state = state }
  if err then
    model.error = err
    return show_tip(view, model)
  end
  local ok, why = source_ok(view)
  if not ok then
    model.nosource = why
    return show_tip(view, model)
  end
  if not opts.force and (state == 'saved' or state == 'outdated') then
    return show_tip(view, model)
  end
  model.pending = true
  local token = show_tip(view, model)
  if view.requests.explain then
    view.requests.explain:cancel()
  end
  local P = provider()
  local prompt = P.explanation_prompt(code, name, ctx.selection, ctx.sentence, ctx.section_text)
  local handle
  handle = P.run('explanation', prompt, function(res, perr)
    if view.requests.explain == handle then
      view.requests.explain = nil
    end
    if not res then
      model.pending, model.error = false, perr
      show_tip(view, model, token)
      return
    end
    local new = {
      heading_path = ctx.heading_path, occurrence = ctx.occurrence, origin = ctx.origin, selection = ctx.selection,
      sentence = ctx.sentence, sentence_hash = ctx.sentence_hash, section_units = ctx.current and sorted_keys(ctx.current) or nil,
      language = code, meaning = res.meaning,
      equivalent = res.equivalent, undetermined = res.undetermined, generated_at = store.now(),
    }
    local saved, serr = art:put_explanation(new, entry and entry.sentence_hash or nil)
    show_tip(view, { selection = ctx.selection, entry = new, state = 'saved', save_error = not saved and serr or nil },
      token)
  end)
  view.requests.explain = handle
  return token
end

--- Explain a selection {text, start, finish} in the source buffer.
function M.explain_source(view, sel, opts)
  if M.sync_buffer(view.buf, view.path) then
    return refuse(view, 'The file changed on disk and the view was reloaded. Select the text again.')
  end
  local lines = buf_lines(view.buf)
  local unit = text.sentence_at(lines, sel.start[1], sel.start[2])
  if not unit then
    return refuse(view, 'Select a word or phrase inside a sentence.')
  end
  if not before_or_equal(sel.finish, unit.finish) then
    return refuse(view, 'The selection spans more than one sentence. Select a word or phrase within one sentence.')
  end
  local sec = unit.section
  return M.explain_ctx(view, {
    origin = 'source', heading_path = sec.heading_path, occurrence = sec.occurrence, section_text = sec.text,
    selection = sel.text, sentence = unit.text, sentence_hash = unit.hash, current = text.unit_hashes(lines, sec),
  }, opts)
end

local function explain_key(view, visual, force)
  local win = vim.api.nvim_get_current_win()
  local sel, why
  if visual then
    sel, why = visual_selection(view.buf)
  else
    sel, why = word_selection(view.buf, win)
  end
  if not sel then
    return refuse(view, why)
  end
  return M.explain_source(view, sel, { force = force })
end

---------------------------------------------------------------------------
-- Summary window (US2, US4)
---------------------------------------------------------------------------

local function flash(view, first, last)
  vim.api.nvim_buf_clear_namespace(view.buf, flash_ns, 0, -1)
  local last_line = vim.api.nvim_buf_get_lines(view.buf, last - 1, last, false)[1] or ''
  pcall(vim.api.nvim_buf_set_extmark, view.buf, flash_ns, first - 1, 0, {
    end_row = last - 1, end_col = #last_line, hl_group = 'IncSearch', hl_eol = true,
  })
  view.flash = { first = first, last = last }
  local buf = view.buf
  vim.defer_fn(function()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_clear_namespace(buf, flash_ns, 0, -1)
    end
    if view.flash and view.flash.first == first then
      view.flash = nil
    end
  end, M.FLASH_MS)
end

local function current_section(view)
  local sum = view.sum
  local secs = text.sections(buf_lines(view.buf))
  return text.find_section(secs, sum.section.heading_path, sum.section.occurrence) or sum.section
end

local function move_source(view, row, col)
  local win = source_win(view)
  if not win then
    vim.notify('SpecForge: the source window is closed.', vim.log.levels.WARN)
    return false
  end
  vim.api.nvim_win_set_cursor(win, { row, col or 0 })
  vim.api.nvim_win_call(win, function()
    vim.cmd('normal! zv')
  end)
  return true
end

--- Jump the source cursor to an ID: first in the summarized section, then
--- anywhere in the file.
function M.jump_id(view, id)
  local lines = buf_lines(view.buf)
  local sec = current_section(view)
  local function search(first, last)
    for row = first, last do
      for _, pat in ipairs(text.id_search_patterns(id)) do
        local s = lines[row]:find(pat)
        if s then
          return row, s - 1
        end
      end
    end
  end
  local row, col = search(sec.range[1], sec.range[2])
  if not row then
    row, col = search(1, #lines)
  end
  if not row then
    vim.notify('SpecForge: ' .. id .. ' is not in the source.', vim.log.levels.WARN)
    return nil
  end
  if move_source(view, row, col) then
    flash(view, row, row)
  end
  return row
end

function M.jump_section(view)
  local sec = current_section(view)
  if move_source(view, sec.range[1], 0) then
    flash(view, sec.range[1], sec.range[2])
  end
  return sec.range[1]
end

local function summary_lines(view)
  local sum = view.sum
  local lines, kinds = {}, {}
  local function add(l, kind)
    lines[#lines + 1] = l
    kinds[#lines] = kind
  end
  add(sum.section.heading_path, { kind = 'heading' })
  if sum.short then
    add(M.TEXT.short)
    return lines, kinds
  end
  local e = sum.entry
  if e and sum.state == 'outdated' then
    add(M.TEXT.outdated_summary)
  end
  if sum.nosource then
    add('no source: ' .. sum.nosource)
  end
  if sum.pending then
    add(M.TEXT.generating)
  end
  if sum.error then
    add('Error: ' .. sum.error)
  end
  if sum.unsummarizable then
    add('Cannot summarize this section: ' .. sum.unsummarizable)
  end
  if e and not sum.unsummarizable then
    add('')
    for i, s in ipairs(e.sentences) do
      add(s, { kind = 'sentence', index = i })
    end
    if #text.ids(sum.section.text) == 0 then
      add(M.TEXT.no_ids)
    end
    add('')
    local fid = e.fidelity or {}
    if fid.status == 'faithful' and sum.state ~= 'outdated' then
      add(string.format('derived summary · %s · faithful', fmt_time(e.generated_at)))
    elseif fid.status == 'faithful' then
      add(string.format('derived summary · %s · faithful to the earlier section text', fmt_time(e.generated_at)))
    else
      add(string.format('derived summary · %s · fidelity problems:', fmt_time(e.generated_at)))
      for _, p in ipairs(fid.problems or {}) do
        add(string.format('  %s: %s', p.kind, p.detail))
      end
    end
    if sum.save_error then
      add('Not saved: ' .. sum.save_error)
    end
  elseif not e and not sum.pending and not sum.error and not sum.unsummarizable and sum.nosource then
    add('No saved summary for this section.')
  end
  add('')
  add('[Enter] jump to ID or section  [K] explain  [gS] regenerate  [q] close')
  return lines, kinds
end
M._summary_lines = summary_lines

local function summary_explain(view, visual, force)
  local sum = view.sum
  local win = vim.api.nvim_get_current_win()
  local sel, why
  if visual then
    sel, why = visual_selection(view.sum_buf)
  else
    sel, why = word_selection(view.sum_buf, win)
  end
  if not sel then
    return refuse(view, why)
  end
  local kind = sum and sum.kinds[sel.start[1]]
  if not kind or kind.kind ~= 'sentence' or not sum.entry then
    return refuse(view, 'Select a word or phrase in a summary sentence.')
  end
  if sel.finish[1] ~= sel.start[1] then
    return refuse(view, 'The selection spans more than one sentence. Select a word or phrase within one sentence.')
  end
  local current = {}
  for _, s in ipairs(sum.entry.sentences) do
    current[text.sha256(s)] = s
  end
  local sentence = sum.entry.sentences[kind.index]
  return M.explain_ctx(view, {
    origin = 'summary', heading_path = sum.section.heading_path, occurrence = sum.section.occurrence,
    section_text = sum.section.text, selection = sel.text, sentence = sentence, sentence_hash = text.sha256(sentence),
    current = current,
  }, { force = force })
end

local function summary_enter(view)
  local sum = view.sum
  if not sum then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(0)
  local kind = sum.kinds[cur[1]]
  if kind and kind.kind == 'heading' then
    return M.jump_section(view)
  end
  if kind and kind.kind == 'sentence' then
    local line = vim.api.nvim_buf_get_lines(view.sum_buf, cur[1] - 1, cur[1], false)[1] or ''
    for _, f in ipairs(text.id_spans(line)) do
      if cur[2] + 1 >= f.s and cur[2] + 1 <= f.e then
        return M.jump_id(view, f.id)
      end
    end
  end
  vim.notify('SpecForge: no requirement ID under the cursor.', vim.log.levels.INFO)
end

local function ensure_summary_window(view)
  if not (view.sum_buf and vim.api.nvim_buf_is_valid(view.sum_buf)) then
    view.sum_buf = scratch('specforge://summary/' .. view.buf, 'specforge-summary')
    local b = view.sum_buf
    local function map(modes, lhs, fn)
      vim.keymap.set(modes, lhs, fn, { buffer = b, nowait = true, silent = true })
    end
    map('n', '<CR>', function() summary_enter(view) end)
    map('n', 'K', function() summary_explain(view, false, false) end)
    map('x', 'K', function() summary_explain(view, true, false) end)
    map('n', 'gK', function() summary_explain(view, false, true) end)
    map('x', 'gK', function() summary_explain(view, true, true) end)
    map('n', 'gS', function() M.summarize(view, { force = true, section = view.sum and view.sum.section }) end)
    map('n', 'q', function()
      if view.tip then
        close_tip(view)
      else
        M.close_summary(view)
      end
    end)
  end
  local win = view.sum_win
  if not (win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == view.sum_buf) then
    local src = source_win(view) or vim.api.nvim_get_current_win()
    win = vim.api.nvim_open_win(view.sum_buf, false, {
      split = 'right', win = src, width = math.max(30, math.floor(vim.api.nvim_win_get_width(src) * 0.45)),
    })
    aux_window(win)
    view.sum_win = win
  end
  return win
end

local function render_summary(view)
  ensure_summary_window(view)
  local lines, kinds = summary_lines(view)
  view.sum.kinds = kinds
  set_lines(view.sum_buf, lines)
end
M._render_summary = render_summary

function M.close_summary(view)
  if view.sum_win and vim.api.nvim_win_is_valid(view.sum_win) then
    pcall(vim.api.nvim_win_close, view.sum_win, true)
  end
  view.sum_win = nil
end

local function key_of(sec)
  return sec.heading_path .. '\0' .. sec.occurrence
end

--- Show (or with force regenerate) the summary of the section under the
--- source cursor, or of opts.section.
function M.summarize(view, opts)
  opts = opts or {}
  M.sync_buffer(view.buf, view.path)
  local lines = buf_lines(view.buf)
  local secs = text.sections(lines)
  local sec
  if opts.section then
    sec = text.find_section(secs, opts.section.heading_path, opts.section.occurrence)
  else
    local win = source_win(view) or vim.api.nvim_get_current_win()
    sec = text.section_at(secs, vim.api.nvim_win_get_cursor(win)[1])
  end
  if not sec then
    vim.notify('SpecForge: no section here to summarize.', vim.log.levels.INFO)
    return
  end
  local key = key_of(sec)
  view.sum = { section = sec, key = key }
  if text.word_count(sec.text) <= M.SHORT_WORDS then
    view.sum.short = true
    return render_summary(view)
  end
  local art = store.artifact(view.project, view.relpath)
  local state, entry, err = art:get_summary(sec.heading_path, sec.occurrence, sec.text_hash)
  view.sum.entry, view.sum.state = entry, state
  if err then
    view.sum.error = err
    return render_summary(view)
  end
  local ok, why = source_ok(view)
  if not ok then
    view.sum.nosource = why
    return render_summary(view)
  end
  if not opts.force and entry then
    return render_summary(view)
  end
  view.sum.pending = true
  render_summary(view)
  if view.requests.summary then
    view.requests.summary:cancel()
  end
  local P = provider()
  local limits = fidelity.limits(sec)
  local prompt = P.summary_prompt(sec.heading_path, sec.text, limits)
  local handle
  handle = P.run('summary', prompt, function(res, perr)
    if view.requests.summary == handle then
      view.requests.summary = nil
    end
    local showing = view.sum and view.sum.key == key and view.sum.pending
    local function show(fields)
      if showing and vim.api.nvim_buf_is_valid(view.buf) then
        view.sum = vim.tbl_extend('force', { section = sec, key = key, entry = entry, state = state }, fields)
        render_summary(view)
      end
    end
    if not res then
      return show({ error = perr })
    end
    if res.unsummarizable then
      return show({ unsummarizable = res.unsummarizable })
    end
    local new = {
      heading_path = sec.heading_path, occurrence = sec.occurrence, text_hash = sec.text_hash,
      sentences = res.sentences, generated_at = store.now(), provider = handle.provider,
      fidelity = fidelity.check(sec, res.sentences),
    }
    local saved, serr = art:put_summary(new)
    show({ entry = new, state = 'saved', save_error = not saved and serr or nil })
  end)
  view.requests.summary = handle
end

---------------------------------------------------------------------------
-- Attaching
---------------------------------------------------------------------------

local function detach(view)
  for _, h in pairs(view.requests) do
    h:cancel()
  end
  view.requests = {}
  close_tip(view)
  M.close_summary(view)
  M.views[view.buf] = nil
end

--- Key-hint plugins (which-key) learn a buffer's mappings on BufNew and
--- BufEnter, which the read-only view suppresses for repository files. Run
--- only those plugins' own autocommand groups for this buffer, so other
--- autocommands stay suppressed and the reader keys are not shadowed (for
--- example by which-key passing `gs` to Neovim's built-in sleep).
M.KEY_HINT_GROUPS = { 'wk' }

local function announce_keys(buf)
  vim.schedule(function()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    for _, group in ipairs(M.KEY_HINT_GROUPS) do
      if pcall(vim.api.nvim_get_autocmds, { group = group }) then
        for _, event in ipairs({ 'BufNew', 'BufEnter' }) do
          pcall(vim.api.nvim_exec_autocmds, event, { group = group, buffer = buf, modeline = false })
        end
      end
    end
  end)
end
M._announce_keys = announce_keys

--- Attach the reader to a source buffer showing project/relpath. Idempotent.
--- Sets buffer-local keys and the key hint; never contacts the provider.
function M.attach(buf, project, relpath)
  local view = M.views[buf]
  if not view then
    view = { buf = buf, requests = {} }
    M.views[buf] = view
    local function map(modes, lhs, fn, desc)
      vim.keymap.set(modes, lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
    end
    map('n', 'K', function() explain_key(view, false, false) end, 'SpecForge: explain word')
    map('x', 'K', function() explain_key(view, true, false) end, 'SpecForge: explain selection')
    map('n', 'gK', function() explain_key(view, false, true) end, 'SpecForge: explain again')
    map('x', 'gK', function() explain_key(view, true, true) end, 'SpecForge: explain selection again')
    map('n', 'gs', function() M.summarize(view) end, 'SpecForge: section summary')
    map('n', 'gS', function() M.summarize(view, { force = true }) end, 'SpecForge: regenerate section summary')
    vim.api.nvim_create_autocmd('BufWipeout', {
      buffer = buf,
      once = true,
      callback = function()
        detach(view)
      end,
    })
  end
  view.project, view.relpath = project, relpath
  view.path = project .. '/' .. relpath
  announce_keys(buf)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  pcall(vim.api.nvim_buf_set_extmark, buf, ns, 0, 0, {
    virt_text = { { M.KEY_HINT, 'Comment' } }, virt_text_pos = 'eol',
  })
  return view
end

function M.view(buf)
  return M.views[buf]
end

--- Reset module state (tests only).
function M._reset()
  for _, view in pairs(vim.tbl_values(M.views)) do
    detach(view)
  end
  M.views = {}
end

M._ns = ns
M._flash_ns = flash_ns

return M
