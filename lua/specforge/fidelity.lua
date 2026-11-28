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

--- FR-003 limits for a section: max sentences and max words.
function M.limits(section)
  local units = text.units(section)
  return { max_sentences = #units, max_words = math.floor(text.word_count(section.text) / 2), units = units }
end

--- Modal words used with each ID: the modals of the first unit naming it.
local function modals_by_id(units)
  local out = {}
  for _, u in ipairs(units) do
    local mods = text.modals(text.strip_ids_and_protected(text.plain(u)))
    for _, id in ipairs(text.ids(text.plain(u))) do
      if not out[id] then
        out[id] = mods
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
  local src_modals = modals_by_id(body)
  local sum_modals = {}
  for _, s in ipairs(sentences) do
    local mods = text.modals(text.strip_ids_and_protected(text.plain(s)))
    for _, id in ipairs(text.ids(text.plain(s))) do
      sum_modals[id] = sum_modals[id] or {}
      for _, m in ipairs(mods) do
        sum_modals[id][m] = true
      end
    end
  end
  for _, id in ipairs(text.ids(source)) do
    if sum_ids[id] then
      local have = sum_modals[id] or {}
      local missing = {}
      for _, m in ipairs(src_modals[id] or {}) do
        if not have[m] and not vim.tbl_contains(missing, m) then
          missing[#missing + 1] = m
        end
      end
      if #missing > 0 then
        local found = vim.tbl_keys(have)
        table.sort(found)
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
        ok = units_seen[n.unit] or units_seen[n.unit:gsub('s$', '')] or units_seen[n.unit .. 's'] or false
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
