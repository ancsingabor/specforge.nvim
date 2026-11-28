-- Deterministic fidelity check of a section summary against its section
-- (FR-003, FR-004, FR-006). Everything is read from the summary text itself;
-- the provider's own claims are never trusted.
local text = require('specforge.text')

local M = {}

M.KINDS = { 'missing_id', 'modal_changed', 'number_missing', 'protected_changed', 'uncertainty_missing',
  'exception_missing', 'too_many_sentences', 'too_long' }

local function set_of(list)
  local s = {}
  for _, v in ipairs(list) do
    s[v] = true
  end
  return s
end

--- FR-003 limits for a section: max sentences (one per requirement,
--- scenario or paragraph: the non-heading units) and max words.
function M.limits(section)
  local units, spans = text.units(section)
  local body = 0
  for _, u in ipairs(spans) do
    if u.kind ~= 'heading' then
      body = body + 1
    end
  end
  return { max_sentences = math.max(body, 1), max_words = math.floor(text.word_count(section.text) / 2), units = units }
end

local function modal_set(s)
  local set = {}
  for _, m in ipairs(text.modals(text.strip_ids_and_protected(s))) do
    set[m] = true
  end
  return set
end

--- Source modal words per ID: a unit's modal words belong to the ID that
--- opens it (its first ID), so a reference to another ID inside a
--- requirement does not take that requirement's strength.
local function source_modals(units)
  local out = {}
  for _, u in ipairs(units) do
    local plain = text.plain(u)
    local first = text.id_spans(plain)[1]
    if first then
      out[first.id] = out[first.id] or {}
      for m in pairs(modal_set(plain)) do
        out[first.id][m] = true
      end
    end
  end
  return out
end

--- Summary modal words per ID. Within a sentence, the text from one ID up to
--- the next ID belongs to that ID (text before the first ID belongs to the
--- first). A segment with no modal word, as in "FR-001 and FR-002 MUST …",
--- takes the modal words of the next segment that has them.
local function summary_modals(sentences)
  local out = {}
  for _, sentence in ipairs(sentences) do
    local plain = text.plain(sentence)
    local spans = text.id_spans(plain)
    local segs = {}
    for i, sp in ipairs(spans) do
      local from = i == 1 and 1 or sp.s
      local to = spans[i + 1] and (spans[i + 1].s - 1) or #plain
      local mods = modal_set(plain:sub(from, to))
      if #segs > 0 and segs[#segs].id == sp.id then
        for m in pairs(mods) do
          segs[#segs].mods[m] = true
        end
      else
        segs[#segs + 1] = { id = sp.id, mods = mods }
      end
    end
    local inherited = {}
    for i = #segs, 1, -1 do
      if next(segs[i].mods) then
        inherited = segs[i].mods
      else
        segs[i].mods = inherited
      end
    end
    for _, seg in ipairs(segs) do
      out[seg.id] = out[seg.id] or {}
      for m in pairs(seg.mods) do
        out[seg.id][m] = true
      end
    end
  end
  return out
end

--- check(section, sentences) -> { status = 'faithful' } or
--- { status = 'problems', problems = { {kind, detail}, ... } }.
--- `section` is a text.sections() entry; `sentences` the summary entries.
function M.check(section, sentences)
  local problems = {}
  local function add(kind, detail)
    problems[#problems + 1] = { kind = kind, detail = detail }
  end
  local limits = M.limits(section)
  local _, spans = text.units(section)
  -- IDs come from every unit; numbers, modal words, protected text and
  -- markers come from the body (a heading such as a session date is shown
  -- with the summary and need not be repeated).
  local units, body = {}, {}
  for _, u in ipairs(spans) do
    units[#units + 1] = u.text
    if u.kind ~= 'heading' then
      body[#body + 1] = u.text
    end
  end
  local source = text.plain(table.concat(units, '\n'))
  local source_body = text.plain(table.concat(body, '\n'))
  local summary = text.plain(table.concat(sentences, '\n'))

  -- IDs, read from the summary text.
  local sum_ids = set_of(text.ids(summary))
  for _, id in ipairs(text.ids(source)) do
    if not sum_ids[id] then
      add('missing_id', id)
    end
  end

  -- Modal strength per ID, without regard to case.
  local src_modals = source_modals(body)
  local sum_modals = summary_modals(sentences)
  local order = { 'MUST NOT', 'MUST', 'SHOULD', 'MAY' }
  for _, id in ipairs(text.ids(source)) do
    if sum_ids[id] and src_modals[id] then
      local have = sum_modals[id] or {}
      local missing, found = {}, {}
      for _, m in ipairs(order) do
        if src_modals[id][m] and not have[m] then
          missing[#missing + 1] = m
        end
        if have[m] then
          found[#found + 1] = m
        end
      end
      if #missing > 0 then
        add('modal_changed', string.format('%s: %s expected, found %s', id, table.concat(missing, ', '),
          #found > 0 and table.concat(found, ', ') or 'none'))
      end
    end
  end

  -- Numbers and units.
  local sum_numbers = {}
  for _, n in ipairs(text.numbers(summary)) do
    sum_numbers[n.value] = sum_numbers[n.value] or {}
    sum_numbers[n.value][n.unit or ''] = true
  end
  local reported = {}
  for _, n in ipairs(text.numbers(source_body)) do
    local key = n.value .. ' ' .. (n.unit or '')
    if not reported[key] then
      local units_seen = sum_numbers[n.value]
      local ok = units_seen ~= nil
      if ok and n.unit then
        -- The same unit, allowing singular and plural of word units
        -- ("3 times", "1 time"); short symbols such as "s" must match exactly.
        local u = n.unit
        ok = units_seen[u] or (#u > 2 and (units_seen[(u:gsub('s$', ''))] or units_seen[u .. 's'])) or false
      end
      if not ok then
        reported[key] = true
        add('number_missing', vim.trim(key))
      end
    end
  end

  -- Protected text must appear unchanged.
  local raw_summary = table.concat(sentences, '\n')
  for _, p in ipairs(text.protected(table.concat(body, '\n'))) do
    if not raw_summary:find(p, 1, true) then
      add('protected_changed', p)
    end
  end

  -- Uncertainty and exceptions: at least as many of each kind.
  local function markers(kind_name, fn)
    local src, sum = fn(source_body), fn(summary)
    local kinds = vim.tbl_keys(src)
    table.sort(kinds)
    for _, k in ipairs(kinds) do
      if (sum[k] or 0) < src[k] then
        add(kind_name, string.format('%s (%d in section, %d in summary)', k, src[k], sum[k] or 0))
      end
    end
  end
  markers('uncertainty_missing', text.uncertainty)
  markers('exception_missing', text.exceptions)

  -- FR-003 limits.
  local n_sentences = 0
  for _, s in ipairs(sentences) do
    n_sentences = n_sentences + math.max(#text.split_sentences(s), 1)
  end
  if n_sentences > limits.max_sentences then
    add('too_many_sentences', string.format('%d sentences, limit %d', n_sentences, limits.max_sentences))
  end
  local words = text.word_count(summary)
  if words > limits.max_words then
    add('too_long', string.format('%d words, limit %d', words, limits.max_words))
  end

  if #problems == 0 then
    return { status = 'faithful' }
  end
  return { status = 'problems', problems = problems }
end

return M
