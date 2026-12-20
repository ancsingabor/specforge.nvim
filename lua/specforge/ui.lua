-- SpecForge named styles (feature 008, research R1–R3).
--
-- Every colour or emphasis SpecForge uses comes from one of these names. A
-- developer or colourscheme may define any of them; that definition wins,
-- because SpecForge defines its defaults with `default = true` (FR-002).
--
--   SpecForgeAgentBlocked   -> DiagnosticError  state word "blocked"; the `!` inbox mark
--   SpecForgeAgentWaiting   -> DiagnosticWarn   the `?` inbox mark ("waiting")
--   SpecForgeAgentWorking   -> DiagnosticInfo   state word "working"
--   SpecForgeAgentStarting  -> DiagnosticHint   state word "starting"
--   SpecForgeAgentIdle      -> DiagnosticOk     state word "idle"
--   SpecForgeAgentDone      -> DiagnosticOk     state word "done"
--   SpecForgeAgentUnknown   -> Comment          state word "unknown"
--   SpecForgeAgentEnded     -> Comment          state word "ended"
--   SpecForgeFeatureActive  -> Title            feature id of a feature with a live agent
--   SpecForgeDim            -> Comment's colour, not italic; artifact rows and the
--                              "· Herdr: <label>" suffix
--   SpecForgeAgentText      -> Comment          inbox: choices, recent output, context
--   SpecForgeStale         -> DiagnosticWarn   Feature 016: the age of old data
--                              ("observed 17 h ago", "last read 3 min ago")
--   SpecForgeUnregistered  -> SpecForgeDim     Feature 017: a worktree not registered yet; slice D picks the style
--   SpecForgeQuestion       -> Visual's background (else CursorLine's) + bold, whole line;
--                              inbox question lines and the dashboard's question excerpt
--
-- The `?` key on the dashboard shows this table, each sample in its style
-- (M.legend). Styles are defined at load and again on every ColorScheme. Marks are placed
-- only from SpecForge's own layout, never from what agent text contains
-- (FR-010).
local M = {}

M.NS = vim.api.nvim_create_namespace('specforge_ui')

M.STYLES = {
  { 'SpecForgeAgentBlocked', 'DiagnosticError' },
  { 'SpecForgeAgentWaiting', 'DiagnosticWarn' },
  { 'SpecForgeAgentWorking', 'DiagnosticInfo' },
  { 'SpecForgeAgentStarting', 'DiagnosticHint' },
  { 'SpecForgeAgentIdle', 'DiagnosticOk' },
  { 'SpecForgeAgentDone', 'DiagnosticOk' },
  { 'SpecForgeAgentUnknown', 'Comment' },
  { 'SpecForgeAgentEnded', 'Comment' },
  { 'SpecForgeFeatureActive', 'Title' },
  { 'SpecForgeAgentText', 'Comment' },
  -- Feature 016: old data's age marker; slice D picks the colour.
  { 'SpecForgeStale', 'DiagnosticWarn' },
  -- Feature 017: a worktree not registered yet; slice D picks the style.
  { 'SpecForgeUnregistered', 'SpecForgeDim' },
}

M.QUESTION = 'SpecForgeQuestion'
M.AGENT_TEXT = 'SpecForgeAgentText'
M.DIM = 'SpecForgeDim'
M.STALE = 'SpecForgeStale'
M.UNREGISTERED = 'SpecForgeUnregistered'
M.FEATURE_ACTIVE = 'SpecForgeFeatureActive'

local STATE_GROUP = {
  blocked = 'SpecForgeAgentBlocked',
  waiting = 'SpecForgeAgentWaiting',
  working = 'SpecForgeAgentWorking',
  starting = 'SpecForgeAgentStarting',
  idle = 'SpecForgeAgentIdle',
  done = 'SpecForgeAgentDone',
  unknown = 'SpecForgeAgentUnknown',
  ended = 'SpecForgeAgentEnded',
}

-- The two styles that cannot be plain links, and what SpecForge last gave
-- each of them (research R2). A link would bring Comment's italic to Dim, and
-- the question band adds bold to Visual's background.
local last = {}

local function same(a, b)
  return a ~= nil and b ~= nil and vim.deep_equal(a, b)
end

local function attrs_of(name)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  return ok and hl or {}
end

local function question_attrs()
  -- GUI and 256-colour backgrounds, each from the first group that has one
  -- (Review 1 N1: without termguicolors the band needs ctermbg).
  local attrs = { bold = true }
  for _, key in ipairs({ 'bg', 'ctermbg' }) do
    for _, name in ipairs({ 'Visual', 'CursorLine' }) do
      local hl = attrs_of(name)
      if hl[key] then
        attrs[key] = hl[key]
        break
      end
    end
  end
  return attrs
end

-- Comment's colour without its italic; NonText's if Comment has none.
local function dim_attrs()
  for _, name in ipairs({ 'Comment', 'NonText' }) do
    local hl = attrs_of(name)
    if hl.fg or hl.ctermfg then
      return { fg = hl.fg, ctermfg = hl.ctermfg }
    end
  end
  return { link = 'Comment' }
end

local COMPUTED = {
  { M.DIM, dim_attrs },
  { M.QUESTION, question_attrs },
}

local function define()
  for _, s in ipairs(M.STYLES) do
    pcall(vim.api.nvim_set_hl, 0, s[1], { link = s[2], default = true })
  end
  for _, c in ipairs(COMPUTED) do
    local name, build = c[1], c[2]
    local ok, cur = pcall(vim.api.nvim_get_hl, 0, { name = name, link = true })
    cur = ok and cur or {}
    -- Empty, or still exactly what SpecForge set: (re)define it. Anything else
    -- is the developer's or the colourscheme's definition.
    if next(cur) == nil or same(cur, last[name]) then
      local attrs = build()
      pcall(vim.api.nvim_set_hl, 0, name, attrs)
      local ok2, got = pcall(vim.api.nvim_get_hl, 0, { name = name, link = true })
      last[name] = ok2 and got or attrs
    end
  end
end

function M.setup()
  define()
  local group = vim.api.nvim_create_augroup('SpecForgeUI', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = define })
end

-- Apply marks to buf: { line, col_start, col_end, group } or
-- { line, whole_line = true, group }. Lines and columns are 0-based.
function M.apply(buf, marks)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  pcall(vim.api.nvim_buf_clear_namespace, buf, M.NS, 0, -1)
  for _, m in ipairs(marks or {}) do
    if m.whole_line then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, 0, { line_hl_group = m.group, priority = 200, strict = false })
    elseif m.col_end and m.col_end > m.col_start then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, m.col_start, {
        end_col = m.col_end,
        hl_group = m.group,
        priority = 200,
        strict = false,
      })
    end
  end
end

function M.state_group(state)
  return STATE_GROUP[state]
end

-- The colour legend: { sample, group, meaning } rows (FR-003: each colour
-- repeats what its word already says). Samples are ASCII except the arrow.
M.LEGEND = {
  { 'blocked  !', 'SpecForgeAgentBlocked', 'the agent is stuck on a prompt or menu and needs you now' },
  { '?', 'SpecForgeAgentWaiting', 'the agent asked a question and waits for your answer' },
  { 'working', 'SpecForgeAgentWorking', 'the agent is busy' },
  { 'starting', 'SpecForgeAgentStarting', 'the agent is launching' },
  { 'idle  done', 'SpecForgeAgentIdle', 'the agent finished its turn: your move' },
  { 'unknown  ended', 'SpecForgeAgentUnknown', 'the state cannot be read, or the agent is gone' },
  { '008-feature', 'SpecForgeFeatureActive', 'a feature with at least one agent that has not ended' },
  { 'spec.md  present', 'SpecForgeDim', 'background: constitution and artifact rows, "· Herdr: <name>"' },
  { '17 h ago', 'SpecForgeStale', 'old data: the last read failed or a re-read is pending' },
  { 'Question', 'SpecForgeQuestion', "inbox: the agent's question" },
  { 'choice, output', 'SpecForgeAgentText', "inbox: the agent's own words (SpecForge's are plain)" },
  -- Not colours: how an agent row says it was placed (no style).
  { '[by tag]', nil, "placed by the workspace's feature tag, which n and w set" },
  { '[by branch]', nil, "placed by the worktree's branch name" },
  { '[by current feature]', nil, "placed by Spec Kit's current feature in that folder" },
  { 'Herdr: <name>', nil, "the Herdr workspace's own name, when it differs from the feature" },
  { 'SpecForge model calls today', nil, "SpecForge's own model calls today (not coding agents); U shows totals" },
}

-- Lines and marks for the legend window.
function M.legend()
  local width = 0
  for _, r in ipairs(M.LEGEND) do
    width = math.max(width, #r[1])
  end
  local lines, marks = { 'SpecForge colours (the word always says the same thing)', '' }, {}
  for _, r in ipairs(M.LEGEND) do
    local line = '  ' .. r[1] .. string.rep(' ', width - #r[1]) .. '   ' .. r[3]
    table.insert(lines, line)
    if not r[2] then
      -- explanation only, no style
    elseif r[2] == M.QUESTION then
      table.insert(marks, { line = #lines - 1, col_start = 2, col_end = 2 + #r[1], group = r[2] })
    else
      -- Each word of the sample in its style, not the gaps.
      local from = 1
      while true do
        local a, b = r[1]:find('%S+', from)
        if not a then
          break
        end
        table.insert(marks, { line = #lines - 1, col_start = 1 + a, col_end = 2 + b, group = r[2] })
        from = b + 1
      end
    end
  end
  table.insert(lines, '')
  table.insert(lines, '[q] close')
  return lines, marks
end

return M
