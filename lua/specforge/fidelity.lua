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

--- Split text into ID segments. Forward: an ID owns the text from itself to
--- the next ID ("FR-001: … MUST …; FR-002 MAY …"). Backward: an ID owns the
--- text since the previous ID ("… MUST … (FR-001)"). Text before the first
--- ID (forward) or after the last ID (backward) belongs to no ID. A segment
--- without modal words takes them from its neighbour: the next one going
--- forward ("FR-001 and FR-002 MUST …"), the previous one going backward
--- ("… MUST … (FR-001, FR-002)").
local function segment_modals(plain, backward)
  local spans = text.id_spans(plain)
  local segs = {}
  for i, sp in ipairs(spans) do
    local from, to
    if backward then
      from = i == 1 and 1 or (spans[i - 1].e + 1)
      to = sp.e
    else
      from = sp.s
      to = spans[i + 1] and (spans[i + 1].s - 1) or #plain
    end
    local mods = modal_set(plain:sub(from, to))
    if #segs > 0 and segs[#segs].id == sp.id then
      for m in pairs(mods) do
        segs[#segs].mods[m] = true
      end
    else
      segs[#segs + 1] = { id = sp.id, mods = mods }
    end
  end
  local carry = {}
  local first, last, step = #segs, 1, -1
  if backward then
    first, last, step = 1, #segs, 1
  end
  for i = first, last, step do
    if next(segs[i].mods) then
      carry = segs[i].mods
    else
      segs[i].mods = carry
    end
  end
  local out = {}
  for _, seg in ipairs(segs) do
    out[seg.id] = out[seg.id] or {}
    for m in pairs(seg.mods) do
      out[seg.id][m] = true
    end
  end
  return out
end

--- How a sentence cites its IDs: 'cite' when every ID is a citation (inside
--- brackets, or in a group that ends the sentence), 'lead' when none is,
--- 'mixed' otherwise.
local function id_style(plain)
  local spans = text.id_spans(plain)
  local citing, leading = 0, 0
  for _, sp in ipairs(spans) do
    local before = plain:sub(1, sp.s - 1)
    local open = 0
    for c in before:gmatch('[%(%)%[%]]') do
      open = open + ((c == '(' or c == '[') and 1 or -1)
    end
    local after = plain:sub(sp.e + 1)
    for _, f in ipairs(text.id_spans(after)) do
      after = after:sub(1, f.s - 1) .. string.rep(' ', f.e - f.s + 1) .. after:sub(f.e + 1)
    end
    after = after:gsub('%f[%a]and%f[%A]', ' '):gsub('[%s,;:%.%)%]!?]', '')
    if open > 0 or after == '' then
      citing = citing + 1
    else
      leading = leading + 1
    end
  end
  if leading == 0 then
    return 'cite'
  elseif citing == 0 then
    return 'lead'
  end
  return 'mixed'
end

local function merge_into(dst, src)
  for id, mods in pairs(src) do
    dst[id] = dst[id] or {}
    for m in pairs(mods) do
      dst[id][m] = true
    end
  end
end

--- Source modal words per ID. A unit that opens with an ID (a requirement
--- such as "**FR-001** …") gives all its modal words to that ID, so a
--- reference such as "Unlike FR-002, … MUST" does not take FR-001's
--- strength. Any other unit is split by ID: backward when it only cites IDs,
--- forward otherwise.
local function source_modals(units)
  local out = {}
  for _, u in ipairs(units) do
    local plain = text.plain(u)
    local first = text.id_spans(plain)[1]
    if first then
      if first.s <= 3 then
        merge_into(out, { [first.id] = modal_set(plain) })
      else
        merge_into(out, segment_modals(plain, id_style(plain) == 'cite'))
      end
    end
  end
  return out
end

--- Summary modal words per ID. A sentence whose IDs all lead their clauses
--- is read forward; one whose IDs are all citations is read backward. A
--- sentence that mixes the two styles must keep every ID's strength in both
--- readings, so an ambiguous sentence is flagged rather than passed.
local function summary_modals(sentences, src)
  local out = {}
  local function keeps(attr)
    for id, mods in pairs(attr) do
      for m in pairs(src[id] or {}) do
        if not mods[m] then
          return false
        end
      end
    end
    return true
  end
  for _, sentence in ipairs(sentences) do
    local plain = text.plain(sentence)
    local style = id_style(plain)
    if style == 'lead' then
      merge_into(out, segment_modals(plain, false))
    elseif style == 'cite' then
      merge_into(out, segment_modals(plain, true))
    else
      local fwd, bwd = segment_modals(plain, false), segment_modals(plain, true)
      if keeps(fwd) and keeps(bwd) then
        merge_into(out, fwd)
      else
        -- Keep only what both readings agree on, so the failure is reported.
        for id, mods in pairs(fwd) do
          local both = {}
          for m in pairs(mods) do
            if bwd[id] and bwd[id][m] then
              both[m] = true
            end
          end
          merge_into(out, { [id] = both })
        end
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
  local sum_modals = summary_modals(sentences, src_modals)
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
        -- Units are canonical (text.UNITS), so spellings and plurals match.
        ok = units_seen[n.unit] or false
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
