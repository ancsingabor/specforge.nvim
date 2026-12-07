-- Pure text analysis for the reader: sections, sentence units, word counts
-- and the pattern extractors shared by the brief check. No editor state.
local M = {}

M.START = '(start)'
M.PATH_SEP = ' › '

local function sha256(s)
  return vim.fn.sha256(s)
end
M.sha256 = sha256

local function rtrim(s)
  return (s:gsub('%s+$', ''))
end

local function trim(s)
  return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end
M.trim = trim

--- Collapse runs of whitespace (including newlines) to one space.
function M.squash(s)
  return trim((s:gsub('%s+', ' ')))
end

---------------------------------------------------------------------------
-- Line classification
---------------------------------------------------------------------------

--- ATX heading: returns level, title or nil.
local function heading(line)
  local hashes, rest = line:match('^ ? ? ?(#+)(.*)$')
  if not hashes or #hashes > 6 then
    return nil
  end
  if rest ~= '' and not rest:match('^%s') then
    return nil
  end
  local title = trim(rest):gsub('%s+#+$', ''):gsub('^#+$', '')
  return #hashes, trim(title)
end
M.heading = heading

--- Fence opener: returns fence char and length.
local function fence(line)
  local ticks = line:match('^ ? ? ?(```+)') or line:match('^ ? ? ?(~~~+)')
  if ticks then
    return ticks:sub(1, 1), #ticks
  end
end

--- Mark each line as code (inside or on a fence) or not.
local function code_mask(lines)
  local mask, open = {}, nil
  for i, line in ipairs(lines) do
    local ch, len = fence(line)
    if open then
      mask[i] = true
      if ch == open.ch and len >= open.len and line:match('^%s*[`~]+%s*$') then
        open = nil
      end
    elseif ch then
      mask[i] = true
      open = { ch = ch, len = len }
    end
  end
  return mask
end

---------------------------------------------------------------------------
-- Sections
---------------------------------------------------------------------------

--- Split lines into sections at ATX headings outside fenced code.
--- Each section: heading_path, occurrence, range {first,last}, level,
--- heading_line (nil for the start section), lines, text, text_hash.
function M.sections(lines)
  local mask = code_mask(lines)
  local out, stack, seen = {}, {}, {}
  local cur
  local function close(last)
    if cur then
      cur.range[2] = last
      local body = {}
      for i = cur.range[1], last do
        body[#body + 1] = rtrim(lines[i])
      end
      cur.lines = body
      cur.text = table.concat(body, '\n')
      cur.text_hash = sha256(cur.text)
      out[#out + 1] = cur
    end
  end
  local function open_section(path, first, level, hl)
    seen[path] = (seen[path] or 0) + 1
    cur = { heading_path = path, occurrence = seen[path], range = { first, first }, level = level, heading_line = hl }
  end
  for i, line in ipairs(lines) do
    local level, title
    if not mask[i] then
      level, title = heading(line)
    end
    if level then
      close(i - 1)
      while #stack > 0 and stack[#stack].level >= level do
        stack[#stack] = nil
      end
      stack[#stack + 1] = { level = level, title = title }
      local parts = {}
      for _, h in ipairs(stack) do
        parts[#parts + 1] = h.title
      end
      open_section(table.concat(parts, M.PATH_SEP), i, level, i)
    elseif i == 1 then
      open_section(M.START, 1, 0, nil)
    end
  end
  close(#lines)
  return out
end

--- The section containing 1-based row, or nil.
function M.section_at(sections, row)
  for _, s in ipairs(sections) do
    if row >= s.range[1] and row <= s.range[2] then
      return s
    end
  end
end

--- Find a section by identity.
function M.find_section(sections, heading_path, occurrence)
  for _, s in ipairs(sections) do
    if s.heading_path == heading_path and s.occurrence == occurrence then
      return s
    end
  end
end

---------------------------------------------------------------------------
-- Sentence units
---------------------------------------------------------------------------

M.ABBREVIATIONS = { 'e.g.', 'i.e.', 'etc.', 'vs.' }

local ITEM = { '^(%s*[-*+]%s+)', '^(%s*%d+[.)]%s+)' }

local function item_marker(line)
  for _, p in ipairs(ITEM) do
    local m = line:match(p)
    if m then
      return m
    end
  end
end

local function is_table_row(line)
  return line:match('^%s*|') ~= nil
end

local function is_table_separator(line)
  return line:match('^%s*|[%s|:%-]+$') ~= nil and line:find('-', 1, true) ~= nil
end

local function ends_with_abbreviation(buf)
  local low = buf:lower()
  for _, a in ipairs(M.ABBREVIATIONS) do
    if low:sub(-#a) == a then
      local before = low:sub(-#a - 1, -#a - 1)
      if before == '' or not before:match('[%w]') then
        return true
      end
    end
  end
  return false
end

--- Split a paragraph made of segments {row, col, text} into sentence units.
local function split_paragraph(segs, out)
  -- Flatten with a position map; lines are joined by '\n'.
  local chars, pos = {}, {}
  for si, seg in ipairs(segs) do
    for c = 1, #seg.text do
      chars[#chars + 1] = seg.text:sub(c, c)
      pos[#chars] = { seg.row, seg.col + c - 1 }
    end
    if si < #segs then
      chars[#chars + 1] = '\n'
      pos[#chars] = { seg.row, seg.col + #seg.text }
    end
  end
  local start = 1
  local function emit(last)
    local s, e = start, last
    while s <= e and chars[s]:match('%s') do
      s = s + 1
    end
    while e >= s and chars[e]:match('%s') do
      e = e - 1
    end
    if s <= e then
      local text = M.squash(table.concat(chars, '', s, e))
      out[#out + 1] = {
        kind = 'sentence',
        text = text,
        start = { pos[s][1], pos[s][2] },
        finish = { pos[e][1], pos[e][2] },
      }
    end
    start = last + 1
  end
  -- Closing quotes and brackets may follow the punctuation: `."`, `.)`, `.”`.
  local function after_closers(j)
    while true do
      local c = chars[j]
      if c == '"' or c == "'" or c == ')' or c == ']' then
        j = j + 1
      elseif c == '\226' and chars[j + 1] == '\128' and (chars[j + 2] == '\157' or chars[j + 2] == '\153') then
        j = j + 3
      else
        return j
      end
    end
  end
  local i = 1
  while i <= #chars do
    local ch = chars[i]
    if ch == '.' or ch == '!' or ch == '?' then
      local j = after_closers(i + 1)
      local nxt = chars[j]
      -- The sentence goes on when a lowercase word follows a quoted or
      -- bracketed ending such as "Done." or an initialism such as "U.S.".
      -- Elsewhere a lowercase word ("npm then …") still starts a sentence.
      local k = j
      while chars[k] and chars[k]:match('%s') do
        k = k + 1
      end
      local lower_next = chars[k] ~= nil and chars[k]:match('%l') ~= nil
      local closed = j > i + 1
      local initialism = ch == '.' and table.concat(chars, '', math.max(start, i - 3), i):match('%f[%w]%u%.%u%.$') ~= nil
      local continues = lower_next and (closed or initialism)
      if (nxt == nil or nxt:match('%s')) and j > start and not continues then
        if ch ~= '.' or not ends_with_abbreviation(table.concat(chars, '', start, i)) then
          emit(j - 1)
          i = j - 1
        end
      end
    end
    i = i + 1
  end
  emit(#chars)
end

--- Sentence units of lines first..last (1-based rows into `lines`). Each
--- unit: kind, text (whitespace squashed, markers removed), start {row,col0},
--- finish {row,col0} (inclusive byte positions).
function M.unit_spans(lines, first, last)
  first, last = first or 1, last or #lines
  local mask = code_mask(lines)
  local out = {}
  local para = {}
  local item -- current list item {segs}
  local code -- current fenced block
  local function flush_para()
    if #para > 0 then
      split_paragraph(para, out)
      para = {}
    end
  end
  local function flush_item()
    if item then
      local parts = {}
      for _, seg in ipairs(item) do
        parts[#parts + 1] = seg.text
      end
      local lastseg = item[#item]
      out[#out + 1] = {
        kind = 'item',
        text = M.squash(table.concat(parts, ' ')),
        start = { item[1].row, item[1].col },
        finish = { lastseg.row, lastseg.col + math.max(#lastseg.text - 1, 0) },
      }
      item = nil
    end
  end
  local function flush_code(row)
    if code then
      out[#out + 1] = {
        kind = 'code',
        text = M.squash(table.concat(code.lines, ' ')),
        start = { code.row, 0 },
        finish = { row, math.max(#lines[row] - 1, 0) },
      }
      code = nil
    end
  end
  for row = first, last do
    local line = lines[row]
    if mask[row] then
      flush_para()
      flush_item()
      if not code then
        code = { row = row, lines = {} }
      elseif not line:match('^%s*[`~]+%s*$') then
        code.lines[#code.lines + 1] = line
      end
      if row == last or not mask[row + 1] then
        flush_code(row)
      end
    elseif line:match('^%s*$') then
      flush_para()
      flush_item()
    else
      local level, title = heading(line)
      local marker = item_marker(line)
      if level then
        flush_para()
        flush_item()
        local col = line:find(title, 1, true) or 1
        out[#out + 1] = {
          kind = 'heading',
          text = title,
          start = { row, col - 1 },
          finish = { row, math.max(#line - 1, 0) },
        }
      elseif is_table_row(line) then
        flush_para()
        flush_item()
        if not is_table_separator(line) then
          local cells = trim(line):gsub('^|', ''):gsub('|$', '')
          local parts = {}
          for cell in (cells .. '|'):gmatch('(.-)|') do
            if trim(cell) ~= '' then
              parts[#parts + 1] = trim(cell)
            end
          end
          local lead = #line:match('^%s*')
          out[#out + 1] = {
            kind = 'row',
            text = table.concat(parts, ' | '),
            start = { row, lead },
            finish = { row, math.max(#line - 1, 0) },
          }
        end
      elseif marker then
        flush_para()
        flush_item()
        item = { { row = row, col = #marker, text = rtrim(line:sub(#marker + 1)) } }
      elseif item and line:match('^%s+') then
        local lead = #line:match('^%s*')
        item[#item + 1] = { row = row, col = lead, text = rtrim(line:sub(lead + 1)) }
      else
        flush_item()
        local lead = #line:match('^%s*')
        local body = line:sub(lead + 1)
        local quote = body:match('^>%s?')
        if quote then
          lead = lead + #quote
          body = body:sub(#quote + 1)
        end
        para[#para + 1] = { row = row, col = lead, text = rtrim(body) }
      end
    end
  end
  flush_para()
  flush_item()
  return out
end

--- Sentence unit texts of a section.
function M.units(section)
  local spans = M.unit_spans(section.lines, 1, #section.lines)
  local texts = {}
  for _, u in ipairs(spans) do
    texts[#texts + 1] = u.text
  end
  return texts, spans
end

local function before_or_equal(a, b)
  return a[1] < b[1] or (a[1] == b[1] and a[2] <= b[2])
end

--- The unit containing (row 1-based, col 0-based) in its section, with
--- sentence hash and section. Returns nil when the position is between units.
function M.sentence_at(lines, row, col, sections)
  sections = sections or M.sections(lines)
  local sec = M.section_at(sections, row)
  if not sec then
    return nil
  end
  local spans = M.unit_spans(lines, sec.range[1], sec.range[2])
  for _, u in ipairs(spans) do
    if before_or_equal(u.start, { row, col }) and before_or_equal({ row, col }, u.finish) then
      u.hash = sha256(u.text)
      u.section = sec
      u.siblings = spans
      return u
    end
  end
  return nil, sec
end

--- The units of one section that overlap the inclusive range start..finish
--- ({row 1-based, col 0-based}), in order, each with hash and section.
--- Returns units, section; or nil, 'sections' when start and finish lie in
--- different sections. A heading unit counts only when the range lies wholly
--- inside it, so a linewise highlight that begins on a heading explains the
--- body below it (Feature 009, research R2).
function M.units_in_range(lines, start, finish, sections)
  sections = sections or M.sections(lines)
  local sec = M.section_at(sections, start[1])
  if sec ~= M.section_at(sections, finish[1]) then
    return nil, 'sections'
  end
  if not sec then
    return {}, nil
  end
  local out = {}
  for _, u in ipairs(M.unit_spans(lines, sec.range[1], sec.range[2])) do
    local overlaps = before_or_equal(u.start, finish) and before_or_equal(start, u.finish)
    local inside = before_or_equal(u.start, start) and before_or_equal(finish, u.finish)
    if overlaps and (u.kind ~= 'heading' or inside) then
      u.hash = sha256(u.text)
      u.section = sec
      out[#out + 1] = u
    end
  end
  return out, sec
end

--- Every unit of a section as hash -> text (to tell an outdated entry from
--- an entry for another sentence).
function M.unit_hashes(lines, sec)
  local map = {}
  for _, u in ipairs(M.unit_spans(lines, sec.range[1], sec.range[2])) do
    map[sha256(u.text)] = u.text
  end
  return map
end

--- Split free text (a brief line) at sentence boundaries.
function M.split_sentences(text)
  local out = {}
  split_paragraph({ { row = 1, col = 0, text = text } }, out)
  local texts = {}
  for _, u in ipairs(out) do
    texts[#texts + 1] = u.text
  end
  return texts
end

---------------------------------------------------------------------------
-- Extractors
---------------------------------------------------------------------------

--- Remove Markdown link targets and emphasis markers; keep visible text.
function M.plain(text)
  local s = text:gsub('%]%b()', ']'):gsub('%[([^%]]*)%]', '%1')
  s = s:gsub('%*%*', ''):gsub('__', '')
  return s
end

local ID_PATTERNS = {
  { '%f[%w]FR%-%d+%f[^%w]', function(m) return m end },
  { '%f[%w]SC%-%d+%f[^%w]', function(m) return m end },
  { '%f[%w]US%d+%f[^%w]', function(m) return m end },
  { '%f[%w]User Story (%d+)%f[^%w]', function(m) return 'US' .. m end, true },
}

--- Every ID occurrence: list of {id (normalized), raw, s, e} in text order.
function M.id_spans(text)
  local found = {}
  for _, p in ipairs(ID_PATTERNS) do
    local init = 1
    while true do
      local s, e, cap = text:find(p[1], init)
      if not s then
        break
      end
      local raw = text:sub(s, e)
      found[#found + 1] = { id = p[2](p[3] and cap or raw), raw = raw, s = s, e = e }
      init = e + 1
    end
  end
  table.sort(found, function(a, b)
    return a.s < b.s
  end)
  return found
end

--- Unique normalized IDs in order of first appearance.
function M.ids(text)
  local out, seen = {}, {}
  for _, f in ipairs(M.id_spans(text)) do
    if not seen[f.id] then
      seen[f.id] = true
      out[#out + 1] = f.id
    end
  end
  return out
end

--- Patterns that match an ID in either written form, for searching lines.
function M.id_search_patterns(id)
  local n = id:match('^US(%d+)$')
  if n then
    return { '%f[%w]US' .. n .. '%f[^%w]', '%f[%w]User Story ' .. n .. '%f[^%w]' }
  end
  return { '%f[%w]' .. vim.pesc(id) .. '%f[^%w]' }
end

--- Modal words in order: 'MUST NOT', 'MUST', 'SHOULD', 'MAY' (any case).
function M.modals(text)
  local out = {}
  local low = text:lower()
  local init = 1
  while true do
    local s, e, word = low:find('%f[%a](%a+)%f[%A]', init)
    if not s then
      break
    end
    if word == 'must' then
      local ns, ne = low:find('^%s+not%f[%A]', e + 1)
      if ns then
        out[#out + 1] = 'MUST NOT'
        e = ne
      else
        out[#out + 1] = 'MUST'
      end
    elseif word == 'should' then
      out[#out + 1] = 'SHOULD'
    elseif word == 'may' then
      out[#out + 1] = 'MAY'
    end
    init = e + 1
  end
  return out
end

--- Protected text: inline code, double-quoted labels and file paths.
--- Returns the inner strings that must appear unchanged.
function M.protected(text)
  local out, seen = {}, {}
  local function add(s)
    s = trim(s)
    if s ~= '' and not seen[s] then
      seen[s] = true
      out[#out + 1] = s
    end
  end
  for code in text:gmatch('`([^`]+)`') do
    add(code)
  end
  local rest = text:gsub('`[^`]*`', ' ')
  for q in rest:gmatch('“([^”]+)”') do
    add(q)
  end
  for q in rest:gmatch('"([^"]+)"') do
    add(q)
  end
  local bare = rest:gsub('“[^”]*”', ' '):gsub('"[^"]*"', ' ')
  for tok in bare:gmatch('%S+') do
    tok = tok:gsub('^[%(%[]+', ''):gsub('[%)%],;:%.]+$', '')
    if tok:find('/', 1, true) and tok:match('%.%a+$') and not tok:find('://', 1, true) then
      add(tok)
    end
  end
  return out
end

--- Text with IDs and protected text removed (for counting words and numbers).
local function strip_ids_and_protected(text)
  local s = text:gsub('`[^`]*`', ' ')
  for _, p in ipairs(M.protected(s)) do
    s = s:gsub(vim.pesc(p), ' ')
  end
  s = s:gsub('“[^”]*”', ' ')
  for _, f in ipairs(ID_PATTERNS) do
    s = s:gsub(f[1], ' ')
  end
  return s
end
M.strip_ids_and_protected = strip_ids_and_protected

--- Words, excluding IDs and protected text. A word has a letter or digit.
function M.word_count(text)
  local n = 0
  for tok in strip_ids_and_protected(M.plain(text)):gmatch('%S+') do
    if tok:match('[%w\128-\255]') then
      n = n + 1
    end
  end
  return n
end

-- Unit spellings and their canonical form, so "5 s" and "5 seconds" match.
M.UNITS = {}
for canon, spellings in pairs({
  ['%'] = { '%', 'percent' }, ms = { 'ms', 'millisecond', 'milliseconds' },
  s = { 's', 'sec', 'secs', 'second', 'seconds' }, min = { 'min', 'mins', 'minute', 'minutes' },
  h = { 'h', 'hour', 'hours' }, day = { 'day', 'days' }, week = { 'week', 'weeks' },
  b = { 'b', 'byte', 'bytes' }, kb = { 'kb', 'kilobyte', 'kilobytes' }, mb = { 'mb', 'megabyte', 'megabytes' },
  gb = { 'gb', 'gigabyte', 'gigabytes' }, tb = { 'tb', 'terabyte', 'terabytes' }, kib = { 'kib' }, mib = { 'mib' },
  gib = { 'gib' }, word = { 'word', 'words' }, character = { 'character', 'characters', 'chars' },
  line = { 'line', 'lines' }, px = { 'px' }, entry = { 'entry', 'entries' }, file = { 'file', 'files' },
  item = { 'item', 'items' }, time = { 'time', 'times' }, request = { 'request', 'requests' },
  sentence = { 'sentence', 'sentences' },
}) do
  for _, u in ipairs(spellings) do
    M.UNITS[u] = canon
  end
end

--- Numbers with optional units: list of {value, unit|nil}. Ordered list
--- markers, IDs and protected text are not numbers.
function M.numbers(text)
  local s = strip_ids_and_protected(M.plain(text))
  s = s:gsub('\n%s*%d+[.)]%s', '\n '):gsub('^%s*%d+[.)]%s', ' ')
  local out = {}
  local init = 1
  while true do
    local a, b = s:find('%f[%w%.]%d[%d.,:]*', init)
    if not a then
      break
    end
    local raw = s:sub(a, b)
    local value = raw:gsub('[.,:]+$', '')
    local unit
    local attached = s:match('^(%a+)%f[%A]', b + 1) or s:match('^%%', b + 1)
    if attached and M.UNITS[attached:lower()] then
      unit = M.UNITS[attached:lower()]
    elseif value == raw then -- a unit never follows sentence punctuation
      local word = s:match('^%s+(%a+)%f[%A]', b + 1)
      if word and M.UNITS[word:lower()] then
        unit = M.UNITS[word:lower()]
      end
    end
    if not s:match('^%a', b + 1) or unit then
      out[#out + 1] = { value = value, unit = unit }
    end
    init = b + 1
  end
  return out
end

local function count_matches(low, patterns)
  local n = 0
  for _, p in ipairs(patterns) do
    for _ in low:gmatch(p) do
      n = n + 1
    end
  end
  return n
end

M.UNCERTAINTY = {
  ['NEEDS CLARIFICATION'] = { '%f[%a]needs clarification%f[%A]' },
  unspecified = { '%f[%a]unspecified%f[%A]' },
  TBD = { '%f[%a]tbd%f[%A]' },
  ['open question'] = { '%f[%a]open questions?%f[%A]' },
}
M.EXCEPTIONS = {
  unless = { '%f[%a]unless%f[%A]' },
  except = { '%f[%a]except%f[%A]', '%f[%a]excepting%f[%A]' },
}

--- Counts per marker kind present in text, e.g. { unspecified = 1 }.
local function marker_counts(text, kinds)
  local low = text:lower()
  local out = {}
  for kind, pats in pairs(kinds) do
    local n = count_matches(low, pats)
    if n > 0 then
      out[kind] = n
    end
  end
  return out
end

function M.uncertainty(text)
  return marker_counts(text, M.UNCERTAINTY)
end

function M.exceptions(text)
  return marker_counts(text, M.EXCEPTIONS)
end

return M
