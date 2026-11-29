-- Deterministic fidelity check of a section summary against its section
-- (FR-003, FR-004, FR-006). Everything is read from the summary text itself;
-- the provider's own claims are never trusted.
local text = require('specforge.text')

local M = {}

M.KINDS = { 'missing_id', 'modal_changed', 'modal_unverifiable', 'number_missing', 'protected_changed', 'uncertainty_missing',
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

local MODAL_ORDER = { 'MUST NOT', 'MUST', 'SHOULD', 'MAY' }

--- Modal words in text order, one entry per occurrence.
local function modal_seq(s)
  return text.modals(text.strip_ids_and_protected(s))
end

local function append_seq(dst, seq)
  vim.list_extend(dst, seq)
end

--- The sequence with consecutive repeats collapsed ("MUST, MUST, MAY" ->
--- "MUST, MAY").
local function collapse(seq)
  local out = {}
  for _, m in ipairs(seq) do
    if out[#out] ~= m then
      out[#out + 1] = m
    end
  end
  return out
end

local function modal_list(set)
  local out = {}
  for _, m in ipairs(MODAL_ORDER) do
    if set[m] then
      out[#out + 1] = m
    end
  end
  return #out > 0 and table.concat(out, ', ') or 'none'
end

local function same_set(a, b)
  for k in pairs(a) do
    if not b[k] then
      return false
    end
  end
  for k in pairs(b) do
    if not a[k] then
      return false
    end
  end
  return true
end

local function unique_ids(plain)
  local out, seen = {}, {}
  for _, sp in ipairs(text.id_spans(plain)) do
    if not seen[sp.id] then
      seen[sp.id] = true
      out[#out + 1] = sp.id
    end
  end
  return out
end

--- Source modal words per ID, only where they can be attributed: a unit
--- that opens with an ID (a requirement such as "**FR-001** …") or a unit
--- that names a single ID. A unit with modal words that names several IDs
--- without opening with one (plan prose such as "… MUST … per FR-002, and
--- … MAY … per FR-005") leaves those IDs unattributed. Returns the strength
--- per ID, the set of IDs whose strength is ambiguous, and each ID's modal
--- words in source order.
local function source_modals(units)
  local out, ambiguous, seqs = {}, {}, {}
  for _, u in ipairs(units) do
    local plain = text.plain(u)
    local spans = text.id_spans(plain)
    if #spans > 0 then
      local mods = modal_set(plain)
      local ids = unique_ids(plain)
      local owner = (spans[1].s <= 3 or #ids == 1) and spans[1].id or nil
      if owner then
        out[owner] = out[owner] or {}
        for m in pairs(mods) do
          out[owner][m] = true
        end
        seqs[owner] = seqs[owner] or {}
        append_seq(seqs[owner], modal_seq(plain))
      elseif next(mods) then
        for _, id in ipairs(ids) do
          ambiguous[id] = true
        end
      end
    end
  end
  for id in pairs(out) do
    ambiguous[id] = nil
  end
  return out, ambiguous, seqs
end

--- Do the IDs of a sentence form one group: adjacent, separated only by
--- commas, slashes, brackets, "and" or "or"?
local function grouped(plain, spans)
  for i = 2, #spans do
    local between = plain:sub(spans[i - 1].e + 1, spans[i].s - 1):lower()
    between = between:gsub('%f[%a]and%f[%A]', ''):gsub('%f[%a]or%f[%A]', '')
    if not between:match('^[%s,;/&%(%)%[%]]*$') then
      return false
    end
  end
  return true
end

--- Check modal strength per ID (FR-004). A summary sentence's modal words
--- belong to the IDs it names when it names one ID or one group of IDs of
--- one strength ("FR-001 and FR-002 MUST …", "… MUST … (FR-001, FR-002)").
--- A sentence that opens with an ID gives its modal words to that ID; other
--- IDs in it are references. Each attributed ID's modal words must equal its
--- source strength (missing and added words are reported) and, when it has
--- several kinds, match the source clause by clause: a different order is
--- modal_changed, and a merge or a clause taking its neighbour's strength
--- (same order once repeats are collapsed) is modal_unverifiable. An ID named only in
--- sentences that cannot be attributed, whose source strength is ambiguous,
--- or that has a contradicting modal word next to it is unverifiable, never
--- passed.
local function check_modals(body, sentences, source_ids, sum_ids, add)
  local src, ambiguous, src_seq = source_modals(body)
  local attributed, unattributable, contradicted, sum_seq = {}, {}, {}, {}
  local mixed_owner = {} -- opening IDs whose sentence also cites other IDs with modal words
  local function credit(id, mods, seq)
    attributed[id] = attributed[id] or {}
    for m in pairs(mods) do
      attributed[id][m] = true
    end
    sum_seq[id] = sum_seq[id] or {}
    append_seq(sum_seq[id], seq)
  end
  for _, sentence in ipairs(sentences) do
    local plain = text.plain(sentence)
    local ids = unique_ids(plain)
    if #ids > 0 then
      local mods = modal_set(plain)
      local seq = modal_seq(plain)
      local shared, same = nil, true
      for _, id in ipairs(ids) do
        if src[id] then
          if shared and not same_set(shared, src[id]) then
            same = false
          end
          shared = shared or src[id]
        elseif #ids > 1 then
          -- An ID of unknown strength (outside the section, or only
          -- referenced in it) cannot share a strength with the others.
          same = false
        end
      end
      local spans = text.id_spans(plain)
      if #ids == 1 or (same and grouped(plain, spans)) then
        -- One ID, or one group of IDs of one strength ("FR-001 and FR-002
        -- MUST …", "… MUST … (FR-001, FR-002)").
        for _, id in ipairs(ids) do
          credit(id, mods, seq)
        end
      elseif spans[1].s <= 3 then
        -- "FR-006: … MUST … (see FR-003)": the opening ID owns the modal
        -- words; the other IDs are references needing a sentence of their
        -- own. A modal word next to a reference (between it and the
        -- neighbouring IDs) that is not part of that ID's strength ("…, and
        -- FR-002 MUST …" or "… MUST compress per FR-002" for a MAY
        -- requirement) makes the reference unverifiable even if another
        -- sentence states it correctly.
        credit(spans[1].id, mods, seq)
        local owner_unknown = not src[spans[1].id]
        if next(mods) then
          mixed_owner[spans[1].id] = true
          if owner_unknown then
            -- "SC-004 and FR-005: … MUST …": the opening ID's strength is
            -- unknown, so nothing it is credited can be checked.
            contradicted[spans[1].id] = true
          end
        end
        for i, sp in ipairs(spans) do
          if sp.id ~= spans[1].id then
            unattributable[sp.id] = true
            -- Modal words on either side of the reference, up to the
            -- neighbouring IDs, must be part of its strength.
            local from = spans[i - 1].e + 1
            local to = spans[i + 1] and (spans[i + 1].s - 1) or #plain
            for m in pairs(modal_set(plain:sub(from, to))) do
              if not (src[sp.id] or {})[m] then
                contradicted[sp.id] = true
              end
            end
            if owner_unknown and next(mods) and (not src[sp.id] or #collapse(src_seq[sp.id]) > 1) then
              -- With an opening ID of unknown strength, the sentence's modal
              -- words may belong to this reference, whose clauses cannot be
              -- checked one by one.
              contradicted[sp.id] = true
            end
          end
        end
      else
        -- IDs of different strength, or not in one group, in a sentence
        -- that does not open with an ID: nothing can be attributed, and a
        -- modal word outside an ID's strength makes that ID unverifiable even
        -- if another sentence states it correctly.
        for _, id in ipairs(ids) do
          unattributable[id] = true
          if next(mods) then
            if not src[id] or #collapse(src_seq[id]) > 1 then
              -- Unknown strength, or several kinds of modal word whose
              -- clause order cannot be checked in a combined sentence.
              contradicted[id] = true
            end
          end
          for m in pairs(mods) do
            if src[id] and not src[id][m] then
              contradicted[id] = true
            end
          end
        end
      end
    end
  end
  local in_section = {}
  for _, id in ipairs(source_ids) do
    in_section[id] = true
  end
  local outside = {}
  for id in pairs(contradicted) do
    if not in_section[id] then
      outside[#outside + 1] = id
    end
  end
  table.sort(outside)
  for _, id in ipairs(outside) do
    add('modal_unverifiable', id .. ': not in this section, but a modal word is next to it')
  end
  for _, id in ipairs(source_ids) do
    if sum_ids[id] then
      if ambiguous[id] then
        add('modal_unverifiable', id .. ': its source sentence names several IDs with modal words')
      elseif contradicted[id] then
        add('modal_unverifiable', id .. ': a modal word next to this reference is not its strength')
      elseif src[id] then
        local have = attributed[id]
        if not have then
          if unattributable[id] then
            add('modal_unverifiable', id .. ': named only in sentences that combine requirements of different strength')
          end
        elseif not same_set(have, src[id]) then
          add('modal_changed', string.format('%s: %s expected, found %s', id, modal_list(src[id]), modal_list(have)))
        elseif #collapse(src_seq[id]) > 1 and mixed_owner[id] then
          -- A reference's clause may supply a modal word the requirement's
          -- own clause lost, so its clause sequence cannot be checked.
          add('modal_unverifiable', id .. ': its sentence also cites other IDs, so its clauses cannot be checked one by one')
        elseif #collapse(src_seq[id]) > 1 and not vim.deep_equal(src_seq[id], sum_seq[id]) then
          -- Several kinds of modal word: the clauses must keep their
          -- strengths in order. If only the collapsed orders match, a clause
          -- may have changed to its neighbour's strength or clauses were
          -- merged; that cannot be told apart, so it is not passed.
          local want, got = collapse(src_seq[id]), collapse(sum_seq[id])
          if vim.deep_equal(want, got) then
            add('modal_unverifiable', string.format('%s: modal words %s expected clause by clause, found %s', id,
              table.concat(src_seq[id], ', '), table.concat(sum_seq[id], ', ')))
          else
            add('modal_changed', string.format('%s: modal words in the order %s expected, found %s', id,
              table.concat(want, ', '), table.concat(got, ', ')))
          end
        end
      end
    end
  end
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
  check_modals(body, sentences, text.ids(source), sum_ids, add)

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
