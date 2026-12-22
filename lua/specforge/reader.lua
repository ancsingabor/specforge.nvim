-- Semantic reader attached to the dashboard's read-only source view for a
-- feature's spec.md and plan.md: word tooltips (K, gK; Feature 002) and the
-- whole-file brief window (gs, gS; Feature 003) with their request
-- lifecycle. The source buffer is never changed and opening never contacts
-- the provider.
local text = require('specforge.text')
local store = require('specforge.store')
local languages = require('specforge.languages')
local brief = require('specforge.brief')
local uv = vim.uv

local M = {}

-- Feature 019 (FR-015): `[key] action` hints from ui.VIEW_KEYS.
M.KEY_HINT = '  SpecForge reader: ' .. require('specforge.ui').hint_text(require('specforge.ui').VIEW_KEYS.Reader)
M.FLASH_MS = 1500
M.SPIN_MS = 250
M.SPINNER = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }
M.BRIEF_HEADING = '(brief)'
M.TEXT = {
  short = 'This file is already short (%d words).',
  too_large = 'This file is too large for a brief (%s words; limit %s).',
  generating = 'Generating brief…',
  explaining = 'Explaining…',
  outdated_brief = 'outdated: file changed · [gS] new brief',
  brief_keys = require('specforge.ui').hint_text({ { 'Enter', 'open' }, { 'K', 'explain' }, { 'gS', 'brief_again' }, { 'q', 'close' } }),
  outdated_explanation = 'outdated: explained for the earlier sentence “%s” · [gK] explain again',
  -- Feature 009 (contracts/reader.md)
  outdated_passage = 'outdated: a sentence of this passage changed · [gK] explain again',
  empty = 'Empty selection: select a word, phrase or passage.',
  blockwise = 'Blockwise selections cannot be explained: select text with v or V.',
  sections = 'The selection spans more than one section. Select text within one section.',
  too_long = 'The selection is longer than 5 sentences or 120 words. Use the file brief (gs) for longer text.',
}
M.MAX_SENTENCES = 5
M.MAX_WORDS = 120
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

--- Feature 013 (research R4): the project a usage record names, the main
--- checkout of the view's checkout (010 layout cache), or the path itself.
local function main_of(path)
  local ok, entries = pcall(function()
    return require('specforge.layout').load()
  end)
  local e = ok and type(entries) == 'table' and entries[path] or nil
  if type(e) == 'table' and type(e.main_checkout) == 'string' then
    return e.main_checkout
  end
  return path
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

--- Read the active visual selection (characterwise or linewise) and leave
--- visual mode. A linewise selection runs from column 0 of its first line to
--- the end of its last line (Feature 009).
local function visual_selection(buf)
  local mode = vim.fn.mode()
  local a, b = vim.fn.getpos('v'), vim.fn.getpos('.')
  vim.cmd('normal! \27')
  if mode == '\22' then
    return nil, M.TEXT.blockwise
  end
  local s, e = { a[2], a[3] - 1 }, { b[2], b[3] - 1 }
  if s[1] > e[1] or (s[1] == e[1] and s[2] > e[2]) then
    s, e = e, s
  end
  local last = vim.api.nvim_buf_get_lines(buf, e[1] - 1, e[1], false)[1] or ''
  if mode == 'V' then
    s[2], e[2] = 0, math.max(#last - 1, 0)
  elseif e[2] >= #last then
    e[2] = math.max(#last - 1, 0)
  elseif #last > 0 then
    e[2] = e[2] + (vim.str_utf_end(last, e[2] + 1) or 0)
  end
  local first = vim.api.nvim_buf_get_lines(buf, s[1] - 1, s[1], false)[1] or ''
  if #first == 0 or (s[1] == e[1] and #last == 0) then
    return nil, M.TEXT.empty
  end
  local joined = M.range_text(buf, s, e)
  if joined == '' then
    return nil, M.TEXT.empty
  end
  return { text = joined, start = s, finish = e, linewise = mode == 'V' }
end

--- Text of buf between inclusive positions s and e, whitespace squashed.
function M.range_text(buf, s, e)
  local last = vim.api.nvim_buf_get_lines(buf, e[1] - 1, e[1], false)[1] or ''
  local parts = vim.api.nvim_buf_get_text(buf, s[1] - 1, s[2], e[1] - 1, math.min(e[2] + 1, #last), {})
  return text.squash(table.concat(parts, ' '))
end

local function before_or_equal(x, y)
  return x[1] < y[1] or (x[1] == y[1] and x[2] <= y[2])
end

local function later(x, y)
  return before_or_equal(x, y) and y or x
end

local function earlier(x, y)
  return before_or_equal(x, y) and x or y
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
  if e and e.kind == 'passage' then
    if model.state == 'outdated' then
      lines[#lines + 1] = M.TEXT.outdated_passage
    end
    if model.nosource then
      lines[#lines + 1] = 'no source: ' .. model.nosource
    end
    if e.undetermined then
      lines[#lines + 1] = M.UNDETERMINED[e.language] or M.UNDETERMINED.en
    else
      lines[#lines + 1] = 'Explanation: ' .. (e.meaning or '')
      for _, n in ipairs(type(e.notes) == 'table' and e.notes or {}) do
        if type(n) == 'table' then
          lines[#lines + 1] = string.format('• %s — %s', tostring(n.term), tostring(n.note))
        end
      end
    end
    lines[#lines + 1] = string.format('derived passage · %s · %s', e.language, fmt_time(e.generated_at))
  elseif e then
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
  local height = math.min(wrap_height(lines, width), math.max(1, vim.o.lines - 4))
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
---   sentence_hash, current } and opts { force }. A passage context
--- (Feature 009) has kind = 'passage' and sentences, sentence_hashes in
--- place of sentence; its sentence_hash is the passage identity hash.
function M.explain_ctx(view, ctx, opts)
  opts = opts or {}
  local passage = ctx.kind == 'passage'
  local code, name = languages.current()
  local art = store.artifact(view.project, view.relpath)
  local lookup = passage and art.get_passage or art.get_explanation
  local state, entry, err = lookup(art, ctx.heading_path, ctx.occurrence, ctx.origin, ctx.selection, code,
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
  local kind, prompt = 'explanation', nil
  if passage then
    kind, prompt = 'passage', P.passage_prompt(code, name, ctx.selection, ctx.sentences, ctx.section_text)
  else
    prompt = P.explanation_prompt(code, name, ctx.selection, ctx.sentence, ctx.section_text)
  end
  local handle
  handle = P.run(kind, prompt, function(res, perr)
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
    if passage then
      new.kind, new.sentences, new.sentence_hashes, new.notes = 'passage', ctx.sentences, ctx.sentence_hashes, res.notes
    end
    local saved, serr = art:put_explanation(new, entry and entry.sentence_hash or nil)
    show_tip(view, { selection = ctx.selection, entry = new, state = 'saved', save_error = not saved and serr or nil },
      token)
  end, { project = main_of(view.project) })
  view.requests.explain = handle
  return token
end

--- Explain the touched units {text, hash}: one unit is a word explanation
--- (Feature 002); 2 to MAX_SENTENCES units within MAX_WORDS words are a
--- passage (Feature 009). base: origin, heading_path, occurrence,
--- section_text, current.
local function explain_units(view, base, units, selection, opts)
  local ctx = vim.tbl_extend('force', {}, base, { selection = selection })
  if #units == 1 then
    ctx.sentence, ctx.sentence_hash = units[1].text, units[1].hash
    return M.explain_ctx(view, ctx, opts)
  end
  if #units > M.MAX_SENTENCES or text.word_count(selection) > M.MAX_WORDS then
    return refuse(view, M.TEXT.too_long)
  end
  local sentences, hashes = {}, {}
  for i, u in ipairs(units) do
    sentences[i], hashes[i] = u.text, u.hash
  end
  ctx.kind, ctx.sentences, ctx.sentence_hashes = 'passage', sentences, hashes
  ctx.sentence_hash = text.sha256(table.concat(hashes, '\n'))
  return M.explain_ctx(view, ctx, opts)
end

--- Explain a selection {text, start, finish} in the source buffer. The
--- highlight is clipped to the units it touches, never widened (research R2).
function M.explain_source(view, sel, opts)
  if M.sync_buffer(view.buf, view.path) then
    return refuse(view, 'The file changed on disk and the view was reloaded. Select the text again.')
  end
  local lines = buf_lines(view.buf)
  local units, sec = text.units_in_range(lines, sel.start, sel.finish)
  if not units then
    return refuse(view, M.TEXT.sections)
  end
  if #units == 0 then
    return refuse(view, M.TEXT.empty)
  end
  local s, f = later(sel.start, units[1].start), earlier(sel.finish, units[#units].finish)
  local selection = sel.text
  if not (vim.deep_equal(s, sel.start) and vim.deep_equal(f, sel.finish)) then
    selection = M.range_text(view.buf, s, f)
  end
  if selection == '' then
    return refuse(view, M.TEXT.empty)
  end
  return explain_units(view, {
    origin = 'source', heading_path = sec.heading_path, occurrence = sec.occurrence, section_text = sec.text,
    current = text.unit_hashes(lines, sec),
  }, units, selection, opts)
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
-- File brief window (Feature 003: US1, US2)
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

--- Jump the source cursor to an ID: where it is defined (bold or in a
--- heading) first, else its first mention.
function M.jump_id(view, id)
  M.sync_buffer(view.buf, view.path)
  local lines = buf_lines(view.buf)
  local pats = text.id_search_patterns(id)
  local function search(defining)
    for row, line in ipairs(lines) do
      for _, pat in ipairs(pats) do
        local s, e = line:find(pat)
        if s and (not defining or line:sub(s - 2, s - 1) == '**' and line:sub(e + 1, e + 2) == '**' or text.heading(line)) then
          return row, s - 1
        end
      end
    end
  end
  local row, col = search(true)
  if not row then
    row, col = search(false)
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

--- Jump to a section by identity; S0 (start of file) is line 1.
function M.jump_section(view, ref)
  M.sync_buffer(view.buf, view.path)
  local lines = buf_lines(view.buf)
  local first, last
  if ref.heading_path == text.START then
    local sec = text.find_section(text.sections(lines), text.START, 1)
    first, last = 1, sec and sec.range[2] or 1
  else
    local sec = text.find_section(text.sections(lines), ref.heading_path, ref.occurrence)
    if not sec then
      vim.notify('SpecForge: Section not found: ' .. tostring(ref.title), vim.log.levels.WARN)
      return nil
    end
    first, last = sec.range[1], sec.range[2]
  end
  if move_source(view, first, 0) then
    flash(view, first, last)
  end
  return first
end

function M.jump_ref(view, ref)
  if ref.kind == 'id' then
    return M.jump_id(view, ref.id)
  elseif ref.kind == 'section' then
    return M.jump_section(view, ref)
  end
  vim.notify('SpecForge: unresolved reference ' .. tostring(ref.raw) .. ' cannot be followed.', vim.log.levels.WARN)
end

local function thousands(n)
  local s = tostring(n)
  local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return (out:gsub('^,', ''))
end

local function spinner_line(view)
  local br = view.br
  local elapsed = math.floor((uv.hrtime() - br.pending) / 1e9)
  local frame = M.SPINNER[math.floor((uv.hrtime() - br.pending) / (M.SPIN_MS * 1e6)) % #M.SPINNER + 1]
  return string.format('%s %s %d s', frame, M.TEXT.generating, elapsed)
end

local function footer_lines(br)
  local e = br.entry
  local out = {}
  if e then
    local check = e.check or {}
    local t = fmt_time(e.generated_at)
    if check.status == 'checked' then
      out[#out + 1] = string.format('derived brief · %s · %s', t,
        br.state == 'outdated' and 'checked against the earlier file' or 'checked')
    else
      out[#out + 1] = string.format('derived brief · %s · problems:', t)
      for _, p in ipairs(check.problems or {}) do
        out[#out + 1] = string.format('  %s: %s', p.kind, p.detail)
      end
    end
    if br.save_error then
      out[#out + 1] = 'Not saved: ' .. br.save_error
    end
  end
  out[#out + 1] = ''
  out[#out + 1] = M.TEXT.brief_keys
  return out
end

--- Line model of the brief window for the view's brief state.
local function brief_model(view)
  local br = view.br
  local notices = {}
  local spinner
  if br.pending then
    spinner = spinner_line(view)
    notices[#notices + 1] = spinner
  end
  if br.error then
    notices[#notices + 1] = 'Brief failed: ' .. br.error
  end
  if br.notice then
    notices[#notices + 1] = br.notice
  end
  if br.nosource then
    notices[#notices + 1] = 'no source: ' .. br.nosource
  end
  if br.entry and br.state == 'outdated' then
    notices[#notices + 1] = M.TEXT.outdated_brief
  end
  if not br.entry and br.nosource then
    notices[#notices + 1] = 'No saved brief for this file.'
  end
  return brief.lines_model(br.entry, view.relpath, { notices = notices, spinner = spinner, footer = footer_lines(br) })
end
M._brief_model = brief_model

local function stop_spinner(view)
  local t = view.brief_timer
  view.brief_timer = nil
  if t then
    t:stop()
    if not t:is_closing() then
      t:close()
    end
  end
end

local function brief_win_valid(view)
  return view.brief_win and vim.api.nvim_win_is_valid(view.brief_win)
    and view.brief_buf and vim.api.nvim_buf_is_valid(view.brief_buf)
    and vim.api.nvim_win_get_buf(view.brief_win) == view.brief_buf
end

local CONTENT = { paragraph = true, decision = true, open_item = true }

local function brief_explain(view, visual, force)
  local br, model = view.br, view.brief_model
  local win = vim.api.nvim_get_current_win()
  local sel, why
  if visual then
    sel, why = visual_selection(view.brief_buf)
  else
    sel, why = word_selection(view.brief_buf, win)
  end
  if not sel then
    return refuse(view, why)
  end
  if not (br and br.entry and model) then
    return refuse(view, 'Select a word or phrase in the brief text (not a title, label, footer or reference list).')
  end
  for row = sel.start[1], sel.finish[1] do
    local info = model.kinds[row]
    if not (info and CONTENT[info.kind]) then
      return refuse(view, 'Select a word or phrase in the brief text (not a title, label, footer or reference list).')
    end
  end
  -- a highlight ending in the next line's number or bullet ends with the
  -- previous line's item text (Review 1 L2)
  local fin = model.kinds[sel.finish[1]]
  if sel.finish[1] > sel.start[1] and sel.finish[2] + 1 < fin.text_s then
    local prev = model.kinds[sel.finish[1] - 1]
    sel = vim.tbl_extend('force', sel, { finish = { sel.finish[1] - 1, prev.text_e - 1 } })
  end
  local first, last = model.kinds[sel.start[1]], model.kinds[sel.finish[1]]
  -- byte columns, 1-based, of the highlight on its first and last lines;
  -- the item prefix is clipped, the reference list is refused unless the
  -- highlight is linewise (it then ends at the item text).
  local s, e = math.max(sel.start[2] + 1, first.text_s), sel.finish[2] + 1
  if sel.linewise then
    e = math.min(e, last.text_e)
  end
  if sel.start[2] + 1 > first.text_e or e > last.text_e then
    return refuse(view, 'Select a word or phrase in the brief text, not in its reference list.')
  end
  if e < last.text_s or (sel.start[1] == sel.finish[1] and e < s) then
    return refuse(view, 'Select a word or phrase in the brief text (not a title, label, footer or reference list).')
  end
  -- the sentences of each touched item that overlap the highlight
  local units, us, ue = {}, nil, nil
  for row = sel.start[1], sel.finish[1] do
    local info = model.kinds[row]
    local item_text = info.item.text
    local off_s = row == sel.start[1] and s - info.text_s + 1 or 1
    local off_e = row == sel.finish[1] and e - info.text_s + 1 or #item_text
    local found, located, pos = false, false, 1
    for _, sen in ipairs(text.split_sentences(item_text)) do
      local a, b = item_text:find(sen, pos, true)
      if a then
        located, pos = true, b + 1
        if a <= off_e and b >= off_s then
          found = true
          units[#units + 1] = { text = sen, hash = text.sha256(sen) }
          us = us or { row, info.text_s + a - 2 }
          ue = { row, info.text_s + b - 2 }
        end
      end
    end
    if not located then -- the item's text could not be split in place
      units[#units + 1] = { text = item_text, hash = text.sha256(item_text) }
      us = us or { row, info.text_s - 1 }
      ue = { row, info.text_e - 1 }
    end
  end
  -- the highlighted item text only, clipped to the touched sentences: never
  -- a line's prefix or reference list
  local hs, he = later({ sel.start[1], s - 1 }, us), earlier({ sel.finish[1], e - 1 }, ue)
  local pieces = {}
  for row = hs[1], he[1] do
    local info = model.kinds[row]
    local a = row == hs[1] and hs[2] or info.text_s - 1
    local b = row == he[1] and he[2] or info.text_e - 1
    pieces[#pieces + 1] = M.range_text(view.brief_buf, { row, a }, { row, b })
  end
  local selection = text.squash(table.concat(pieces, ' '))
  if selection == '' then
    return refuse(view, M.TEXT.empty)
  end
  local body = brief.brief_text(br.entry)
  local current = {}
  for _, piece in ipairs(vim.split(body, '\n', { plain = true })) do
    for _, sen in ipairs(text.split_sentences(piece)) do
      current[text.sha256(sen)] = sen
    end
  end
  return explain_units(view, {
    origin = 'brief', heading_path = M.BRIEF_HEADING, occurrence = 1, section_text = body, current = current,
  }, units, selection, { force = force })
end

local function brief_enter(view)
  local model = view.brief_model
  if not model then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(0)
  local info = model.kinds[cur[1]]
  if info and info.refs then
    for _, r in ipairs(info.refs) do
      if cur[2] + 1 >= r.s and cur[2] + 1 <= r.e then
        return M.jump_ref(view, r.ref)
      end
    end
    if #info.refs == 1 then
      return M.jump_ref(view, info.refs[1].ref)
    end
  end
  vim.notify('SpecForge: no reference under the cursor.', vim.log.levels.INFO)
end

function M.close_brief(view)
  stop_spinner(view)
  if view.brief_win and vim.api.nvim_win_is_valid(view.brief_win) then
    pcall(vim.api.nvim_win_close, view.brief_win, true)
  end
  view.brief_win = nil
end

local function ensure_brief_window(view)
  if not (view.brief_buf and vim.api.nvim_buf_is_valid(view.brief_buf)) then
    view.brief_buf = scratch('specforge://brief/' .. view.buf, 'specforge-brief')
    local b = view.brief_buf
    local function map(modes, lhs, fn, desc)
      vim.keymap.set(modes, lhs, fn, { buffer = b, nowait = true, silent = true, desc = desc })
    end
    map('n', '<CR>', function() brief_enter(view) end)
    map('n', 'K', function() brief_explain(view, false, false) end, 'SpecForge: explain word')
    map('x', 'K', function() brief_explain(view, true, false) end, 'SpecForge: explain selection or passage')
    map('n', 'gK', function() brief_explain(view, false, true) end, 'SpecForge: explain again')
    map('x', 'gK', function() brief_explain(view, true, true) end, 'SpecForge: explain selection or passage again')
    map('n', 'gS', function() M.brief(view, { force = true }) end)
    map('n', 'q', function()
      if view.tip then
        close_tip(view)
      else
        M.close_brief(view)
      end
    end)
  end
  local win = view.brief_win
  if not brief_win_valid(view) then
    local src = source_win(view) or vim.api.nvim_get_current_win()
    win = vim.api.nvim_open_win(view.brief_buf, false, {
      split = 'right', win = src, width = math.max(30, math.floor(vim.api.nvim_win_get_width(src) * 0.45)),
    })
    aux_window(win)
    view.brief_win = win
    vim.api.nvim_create_autocmd('WinClosed', {
      pattern = tostring(win),
      once = true,
      callback = function()
        if view.brief_win == win then
          stop_spinner(view)
          view.brief_win = nil
        end
      end,
    })
  end
  return win
end

local function render_brief(view)
  ensure_brief_window(view)
  local model = brief_model(view)
  view.brief_model = model
  set_lines(view.brief_buf, model.lines)
end
M._render_brief = render_brief

--- Rewrite only the progress line while a brief is generating.
local function tick(view)
  if not (view.br and view.br.pending and brief_win_valid(view) and view.brief_model) then
    return stop_spinner(view)
  end
  for row, info in pairs(view.brief_model.kinds) do
    if info.spinner then
      local l = spinner_line(view)
      view.brief_model.lines[row] = l
      vim.bo[view.brief_buf].modifiable = true
      vim.api.nvim_buf_set_lines(view.brief_buf, row - 1, row, false, { l })
      vim.bo[view.brief_buf].modifiable = false
      vim.bo[view.brief_buf].modified = false
      return
    end
  end
end

local function start_spinner(view)
  stop_spinner(view)
  local t = uv.new_timer()
  view.brief_timer = t
  t:start(M.SPIN_MS, M.SPIN_MS, vim.schedule_wrap(function()
    if view.brief_timer == t then
      tick(view)
    end
  end))
end

--- Show the saved brief of the whole file, or generate one (opts.force
--- regenerates even a current one). Never changes the source.
function M.brief(view, opts)
  opts = opts or {}
  M.sync_buffer(view.buf, view.path)
  local lines = buf_lines(view.buf)
  local running = view.requests.brief
  if running and not opts.force then
    view.br.pending = running.started
    render_brief(view)
    start_spinner(view)
    return
  end
  local n, verdict = brief.size(lines)
  if verdict ~= 'ok' then
    view.br = { notice = verdict == 'short' and string.format(M.TEXT.short, n)
      or string.format(M.TEXT.too_large, thousands(n), thousands(brief.MAX_WORDS)) }
    stop_spinner(view)
    return render_brief(view)
  end
  local art = store.artifact(view.project, view.relpath)
  local hash = brief.file_hash(lines)
  local state, entry, err, note = art:get_brief(hash)
  view.br = { entry = entry, state = state, notice = note }
  if err then
    view.br.error = err
    return render_brief(view)
  end
  local ok, why = source_ok(view)
  if not ok then
    view.br.nosource = why
    return render_brief(view)
  end
  if not opts.force and entry then
    return render_brief(view)
  end
  if running then
    running:cancel()
    view.requests.brief = nil
  end
  local outline = brief.outline(lines)
  local P = provider()
  local prompt = P.brief_prompt(view.relpath, outline, lines)
  local handle
  handle = P.run('brief', prompt, function(res, perr)
    if view.requests.brief == handle then
      view.requests.brief = nil
    end
    local showing = view.br and view.br.pending == handle.started
    local function show(fields)
      if showing then
        stop_spinner(view)
        view.br = vim.tbl_extend('force', { entry = entry, state = state, notice = note }, fields)
        if brief_win_valid(view) and vim.api.nvim_buf_is_valid(view.buf) then
          render_brief(view)
        end
      end
    end
    if not res then
      return show({ error = perr })
    end
    if res.unbriefable then
      return show({ notice = 'Cannot brief this file: ' .. res.unbriefable })
    end
    local function items(list)
      local out = {}
      for _, it in ipairs(list) do
        out[#out + 1] = { text = it.text, refs = brief.resolve(it.refs, outline, lines) }
      end
      return out
    end
    local new = {
      file_hash = hash, what_it_is = res.what_it_is, decisions = items(res.decisions),
      open_items = items(res.open_items), generated_at = store.now(), provider = handle.provider,
    }
    new.check = brief.check(lines, new)
    local saved, serr = art:put_brief(new)
    -- the file may have changed while the brief was generating (Review 1 L1)
    M.sync_buffer(view.buf, view.path)
    local now = vim.api.nvim_buf_is_valid(view.buf) and brief.file_hash(buf_lines(view.buf)) or hash
    show({ entry = new, state = now == hash and 'saved' or 'outdated', save_error = not saved and serr or nil })
  end, { project = main_of(view.project) })
  handle.started = uv.hrtime()
  view.requests.brief = handle
  if not handle.done then
    view.br.pending = handle.started
    render_brief(view)
    start_spinner(view)
  else
    view.br.pending = handle.started
    render_brief(view)
  end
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
  M.close_brief(view)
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
    view = { buf = buf, requests = {}, br = {} }
    M.views[buf] = view
    local function map(modes, lhs, fn, desc)
      vim.keymap.set(modes, lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
    end
    map('n', 'K', function() explain_key(view, false, false) end, 'SpecForge: explain word')
    map('x', 'K', function() explain_key(view, true, false) end, 'SpecForge: explain selection or passage')
    map('n', 'gK', function() explain_key(view, false, true) end, 'SpecForge: explain again')
    map('x', 'gK', function() explain_key(view, true, true) end, 'SpecForge: explain selection or passage again')
    map('n', 'gs', function() M.brief(view) end, 'SpecForge: file brief')
    map('n', 'gS', function() M.brief(view, { force = true }) end, 'SpecForge: regenerate file brief')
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
