-- File brief (Feature 003): pure functions over a file's lines and a brief.
-- File hash, size guards, the numbered section outline sent to the
-- provider, reference resolution, the best-effort brief check (FR-005) and
-- the line model the brief window renders. No editor state, store or
-- provider.
local text = require('specforge.text')

local M = {}

M.SHORT_WORDS = 300
M.MAX_WORDS = 20000
M.BRIEF_WORDS = 300
M.MAX_DECISIONS = 7
M.START_TITLE = 'start of file'

local function rtrim(s)
  return (s:gsub('%s+$', ''))
end

local function file_text(lines)
  return table.concat(lines, '\n')
end

--- sha256 of the file's lines, each with trailing whitespace removed,
--- joined with "\n".
function M.file_hash(lines)
  local out = {}
  for i, l in ipairs(lines) do
    out[i] = rtrim(l)
  end
  return text.sha256(table.concat(out, '\n'))
end

--- Word count of the whole file and a verdict: 'short', 'too_large' or 'ok'.
function M.size(lines)
  local n = text.word_count(file_text(lines))
  if n <= M.SHORT_WORDS then
    return n, 'short'
  elseif n > M.MAX_WORDS then
    return n, 'too_large'
  end
  return n, 'ok'
end

local function last_part(path)
  local parts = vim.split(path, text.PATH_SEP, { plain = true })
  return parts[#parts]
end

--- Every section numbered S1, S2, … in file order; text before the first
--- heading is S0. Each: token, heading_path, occurrence, title, heading_line.
function M.outline(lines)
  local out, n = {}, 0
  for _, s in ipairs(text.sections(lines)) do
    local token, title
    if s.heading_path == text.START then
      token, title = 'S0', M.START_TITLE
    else
      n = n + 1
      token, title = 'S' .. n, last_part(s.heading_path)
    end
    out[#out + 1] = { token = token, heading_path = s.heading_path, occurrence = s.occurrence, title = title,
      heading_line = s.heading_line }
  end
  return out
end

--- The outline as prompt text, one "S<n>: <heading path>" line each.
function M.outline_text(outline)
  local out = {}
  for _, o in ipairs(outline) do
    out[#out + 1] = o.token .. ': ' .. (o.token == 'S0' and '(' .. M.START_TITLE .. ')' or o.heading_path)
  end
  return table.concat(out, '\n')
end

local function id_set(s)
  local set = {}
  for _, id in ipairs(text.ids(s)) do
    set[id] = true
  end
  return set
end

--- Resolve raw provider refs (IDs or S<n> tokens) against the outline sent
--- and the file. Unresolvable refs are kept as { kind = 'unknown', raw }.
function M.resolve(refs, outline, lines)
  local ids = id_set(file_text(lines))
  local by_token = {}
  for _, o in ipairs(outline) do
    by_token[o.token] = o
  end
  local out = {}
  for _, raw in ipairs(refs or {}) do
    raw = vim.trim(raw)
    local o = by_token[raw]
    local found = text.ids(raw)
    if o then
      out[#out + 1] = { kind = 'section', heading_path = o.heading_path, occurrence = o.occurrence, title = o.title }
    elseif #found == 1 and text.id_spans(raw)[1].raw == raw and ids[found[1]] then
      out[#out + 1] = { kind = 'id', id = found[1] }
    elseif raw ~= '' then
      out[#out + 1] = { kind = 'unknown', raw = raw }
    end
  end
  return out
end

--- Display label of a resolved ref.
function M.ref_label(ref)
  if ref.kind == 'id' then
    return ref.id
  elseif ref.kind == 'section' then
    return ref.heading_path == text.START and M.START_TITLE or ref.title
  end
  return '?' .. tostring(ref.raw)
end

---------------------------------------------------------------------------
-- Check (FR-005, best-effort)
---------------------------------------------------------------------------

local function items(brief)
  local out = {}
  for i, d in ipairs(brief.decisions or {}) do
    out[#out + 1] = { label = 'decision ' .. i, item = d }
  end
  for i, d in ipairs(brief.open_items or {}) do
    out[#out + 1] = { label = 'open item ' .. i, item = d }
  end
  return out
end

--- All brief text: what_it_is, decisions and open items (never the refs).
function M.brief_text(brief)
  local parts = { brief.what_it_is or '' }
  for _, it in ipairs(items(brief)) do
    parts[#parts + 1] = it.item.text or ''
  end
  return table.concat(parts, '\n')
end

local function number_key(n)
  return n.value .. '\0' .. (n.unit or '')
end

--- Check a brief against the file it was derived from. Uses only the source
--- lines and the brief's content, never anything the provider says about
--- itself. Returns { status = 'checked' } or { status = 'problems', problems }.
function M.check(lines, brief)
  local src = file_text(lines)
  local src_flat = text.squash(src)
  local body = M.brief_text(brief)
  local problems = {}
  local function add(kind, detail)
    problems[#problems + 1] = { kind = kind, detail = detail }
  end
  local words = text.word_count(body)
  if words > M.BRIEF_WORDS then
    add('too_long', string.format('%d words, limit %d', words, M.BRIEF_WORDS))
  end
  local nd = #(brief.decisions or {})
  if nd > M.MAX_DECISIONS then
    add('too_many_decisions', string.format('%d decisions, limit %d', nd, M.MAX_DECISIONS))
  elseif nd == 0 then
    add('no_decisions', 'the brief has no key decisions')
  end
  local ids = id_set(src)
  for _, it in ipairs(items(brief)) do
    local refs = it.item.refs or {}
    if #refs == 0 then
      add('missing_reference', it.label .. ' has no reference')
    end
    for _, r in ipairs(refs) do
      if r.kind == 'unknown' then
        add('unknown_reference', string.format('%s: %s', it.label, tostring(r.raw)))
      elseif r.kind == 'id' and not ids[r.id] then
        add('unknown_reference', string.format('%s: %s', it.label, r.id))
      end
    end
  end
  for _, id in ipairs(text.ids(body)) do
    if not ids[id] then
      add('unknown_id', id)
    end
  end
  local have = {}
  for _, n in ipairs(text.numbers(src)) do
    have[number_key(n)] = true
    have[n.value] = true
  end
  local seen, nums = {}, {}
  for _, piece in ipairs(vim.split(body, '\n', { plain = true })) do
    vim.list_extend(nums, text.numbers(piece))
  end
  for _, n in ipairs(nums) do
    local key = n.unit and number_key(n) or n.value
    if not have[key] and not seen[key] then
      seen[key] = true
      add('number_not_in_source', n.value .. (n.unit and (' ' .. n.unit) or ''))
    end
  end
  for _, p in ipairs(text.protected(body)) do
    if not src:find(p, 1, true) and not src_flat:find(text.squash(p), 1, true) then
      add('protected_changed', p)
    end
  end
  if #(brief.open_items or {}) == 0 then
    local markers = vim.tbl_keys(text.uncertainty(src))
    if #markers > 0 then
      table.sort(markers)
      add('open_items_missing', 'the file has ' .. table.concat(markers, ', ') .. ' and the brief has no open items')
    end
  end
  if #problems == 0 then
    return { status = 'checked' }
  end
  return { status = 'problems', problems = problems }
end

---------------------------------------------------------------------------
-- Line model (contracts/reader.md)
---------------------------------------------------------------------------

M.ARROW = ' → '

--- Lines of the brief window and, per line, { kind, refs = {{ref, s, e}},
--- text_s, text_e, item } (byte columns, 1-based inclusive). opts:
--- notices (lines under the title), footer (lines after the parts).
function M.lines_model(brief, path, opts)
  opts = opts or {}
  local lines, kinds = {}, {}
  local function add(l, info)
    lines[#lines + 1] = l
    kinds[#lines] = info or { kind = 'blank' }
  end
  add('Brief · ' .. path, { kind = 'title' })
  for _, n in ipairs(opts.notices or {}) do
    add(n, { kind = 'notice', spinner = n == opts.spinner or nil })
  end
  if brief then
    local function item_line(prefix, item, kind, index)
      local l = prefix .. item.text
      local info = { kind = kind, text_s = #prefix + 1, text_e = #l, item = item, index = index, refs = {} }
      if item.refs and #item.refs > 0 then
        info.arrow_s = #l + 1
        l = l .. M.ARROW
        for i, r in ipairs(item.refs) do
          if i > 1 then
            l = l .. ', '
          end
          local label = M.ref_label(r)
          info.refs[#info.refs + 1] = { ref = r, s = #l + 1, e = #l + #label }
          l = l .. label
        end
      end
      add(l, info)
    end
    add('')
    add('What it is', { kind = 'label' })
    item_line('  ', { text = brief.what_it_is or '', refs = {} }, 'paragraph')
    add('')
    add('Key decisions', { kind = 'label' })
    for i, d in ipairs(brief.decisions or {}) do
      item_line('  ' .. i .. '. ', d, 'decision', i)
    end
    if #(brief.open_items or {}) > 0 then
      add('')
      add('Open items', { kind = 'label' })
      for i, d in ipairs(brief.open_items) do
        item_line('  • ', d, 'open_item', i)
      end
    end
  end
  if opts.footer and #opts.footer > 0 then
    add('')
    for _, f in ipairs(opts.footer) do
      add(f, { kind = 'footer' })
    end
  end
  return { lines = lines, kinds = kinds }
end

return M
