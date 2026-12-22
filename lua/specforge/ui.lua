-- SpecForge named styles (feature 008, research R1–R3; feature 019, research R2).
--
-- Every colour or emphasis SpecForge uses comes from one of these names. A
-- developer or colourscheme may define any of them; that definition wins
-- (FR-002): 008's links are defined with `default = true`, and every other
-- group is defined again only while it is empty or still exactly what
-- SpecForge last set.
--
-- 008's groups (links, the same under every preset):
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
--
-- Feature 019: a preset gives every other group its default. It is
-- `vim.g.specforge.ui.preset`: 'herdr' (the default: Herdr's catppuccin /
-- catppuccin-latte values, used when termguicolors is on, else the links) or
-- 'colorscheme' (links only).
--   Group                  herdr (tokens)         colorscheme
--   SpecForgeQuestion      bg surface0, bold      Visual's background (else CursorLine's) + bold:
--                                                 the question band (inbox, dashboard excerpt)
--   SpecForgeAgentText     subtext0, italic       Comment: the agent's own words
--   SpecForgeStale         peach                  DiagnosticWarn: the age of old data (016)
--   SpecForgeUnregistered  overlay0               SpecForgeDim: a worktree not registered yet (017)
--   SpecForgeSection       text, bold             Title: a separator's title
--   SpecForgeRule          overlay0               NonText: a separator's rule characters
--   SpecForgeKey           mauve, bold            Special: `[key]` of a key hint
--   SpecForgeKeyAction     subtext0               Normal: the hint's action word
--   SpecForgeProject       text, bold             Directory + bold: a project's name
--   SpecForgeFeature       text                   Normal: a feature id without a live agent
--   SpecForgePhaseFile     = SpecForgeDim         SpecForgeDim: artifact rows
--   SpecForgeWorkspace     blue, bold             Function: `workspace "<label>"`
--   SpecForgeTab           blue                   Identifier: `tab 2 "<label>"`
--   SpecForgePane          subtext0               Normal: the agent's name on its row
--   SpecForgeQuestionBar   mauve                  Special: the band's `▌`
--   SpecForgeJudge         teal                   DiagnosticHint: the judge's rule `│` and words
--   SpecForgeJudgeLabel    overlay0               SpecForgeDim: `reason (derived):`, `facts:`
--   SpecForgeReply         green                  String: a reply that was sent
--   SpecForgeOk            green                  DiagnosticOk: `confirmed`
--   SpecForgeWarn          yellow                 DiagnosticWarn: `not confirmed`, OUTDATED, UNCERTAIN
--   SpecForgeBuiltin       overlay0               SpecForgeDim: the ` built-in` tag after S1
--   SpecForgeHelpBorder    overlay0               FloatBorder: the help page's border and title
--
-- The `?` key on the dashboard opens the help page (M.help), whose Colours
-- part shows each group with a sample in its style. Styles are defined at
-- load and again on every ColorScheme. Marks are placed only from
-- SpecForge's own layout, never from what agent text contains (008 FR-010).
-- No hex value lives outside this file.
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
}

M.QUESTION = 'SpecForgeQuestion'
M.AGENT_TEXT = 'SpecForgeAgentText'
M.DIM = 'SpecForgeDim'
M.STALE = 'SpecForgeStale'
M.UNREGISTERED = 'SpecForgeUnregistered'
M.FEATURE_ACTIVE = 'SpecForgeFeatureActive'
-- Feature 019
M.SECTION = 'SpecForgeSection'
M.RULE = 'SpecForgeRule'
M.KEY = 'SpecForgeKey'
M.KEY_ACTION = 'SpecForgeKeyAction'
M.PROJECT = 'SpecForgeProject'
M.FEATURE = 'SpecForgeFeature'
M.PHASE_FILE = 'SpecForgePhaseFile'
M.WORKSPACE = 'SpecForgeWorkspace'
M.TAB = 'SpecForgeTab'
M.PANE = 'SpecForgePane'
M.QUESTION_BAR = 'SpecForgeQuestionBar'
M.JUDGE = 'SpecForgeJudge'
M.JUDGE_LABEL = 'SpecForgeJudgeLabel'
M.REPLY = 'SpecForgeReply'
M.OK = 'SpecForgeOk'
M.WARN = 'SpecForgeWarn'
M.BUILTIN = 'SpecForgeBuiltin'
M.HELP_BORDER = 'SpecForgeHelpBorder'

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

-- What SpecForge last gave each group it computes (research R2): such a
-- group is defined again only while it is empty or still exactly this.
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

--- Herdr's default theme tokens (research R1): `catppuccin` for a dark
--- background, `catppuccin-latte` for a light one.
M.TOKENS = {
  dark = {
    text = '#cdd6f4', subtext0 = '#a6adc8', overlay0 = '#6c7086', surface0 = '#313244', mauve = '#cba6f7',
    teal = '#94e2d5', blue = '#89b4fa', green = '#a6e3a1', yellow = '#f9e2af', peach = '#fab387', red = '#f38ba8',
  },
  light = {
    text = '#4c4f69', subtext0 = '#6c6f85', overlay0 = '#9ca0b0', surface0 = '#ccd0da', mauve = '#8839ef',
    teal = '#179299', blue = '#1e66f5', green = '#40a02b', yellow = '#df8e1d', peach = '#fe640b', red = '#d20f39',
  },
}

--- Feature 019 groups: `herdr(tokens)` gives the herdr preset's attributes;
--- `link` is the colorscheme preset (a group name, or a function that
--- computes attributes).
M.NEW_STYLES = {
  { name = 'SpecForgeQuestion', herdr = function(t) return { bg = t.surface0, bold = true } end, link = question_attrs },
  { name = 'SpecForgeAgentText', herdr = function(t) return { fg = t.subtext0, italic = true } end, link = 'Comment' },
  { name = 'SpecForgeStale', herdr = function(t) return { fg = t.peach } end, link = 'DiagnosticWarn' },
  { name = 'SpecForgeUnregistered', herdr = function(t) return { fg = t.overlay0 } end, link = 'SpecForgeDim' },
  { name = 'SpecForgeSection', herdr = function(t) return { fg = t.text, bold = true } end, link = 'Title' },
  { name = 'SpecForgeRule', herdr = function(t) return { fg = t.overlay0 } end, link = 'NonText' },
  { name = 'SpecForgeKey', herdr = function(t) return { fg = t.mauve, bold = true } end, link = 'Special' },
  { name = 'SpecForgeKeyAction', herdr = function(t) return { fg = t.subtext0 } end, link = 'Normal' },
  {
    name = 'SpecForgeProject',
    herdr = function(t) return { fg = t.text, bold = true } end,
    link = function()
      local a = attrs_of('Directory')
      return { fg = a.fg, ctermfg = a.ctermfg, bold = true }
    end,
  },
  { name = 'SpecForgeFeature', herdr = function(t) return { fg = t.text } end, link = 'Normal' },
  { name = 'SpecForgePhaseFile', herdr = function() return { link = 'SpecForgeDim' } end, link = 'SpecForgeDim' },
  { name = 'SpecForgeWorkspace', herdr = function(t) return { fg = t.blue, bold = true } end, link = 'Function' },
  { name = 'SpecForgeTab', herdr = function(t) return { fg = t.blue } end, link = 'Identifier' },
  { name = 'SpecForgePane', herdr = function(t) return { fg = t.subtext0 } end, link = 'Normal' },
  { name = 'SpecForgeQuestionBar', herdr = function(t) return { fg = t.mauve } end, link = 'Special' },
  { name = 'SpecForgeJudge', herdr = function(t) return { fg = t.teal } end, link = 'DiagnosticHint' },
  { name = 'SpecForgeJudgeLabel', herdr = function(t) return { fg = t.overlay0 } end, link = 'SpecForgeDim' },
  { name = 'SpecForgeReply', herdr = function(t) return { fg = t.green } end, link = 'String' },
  { name = 'SpecForgeOk', herdr = function(t) return { fg = t.green } end, link = 'DiagnosticOk' },
  { name = 'SpecForgeWarn', herdr = function(t) return { fg = t.yellow } end, link = 'DiagnosticWarn' },
  { name = 'SpecForgeBuiltin', herdr = function(t) return { fg = t.overlay0 } end, link = 'SpecForgeDim' },
  { name = 'SpecForgeHelpBorder', herdr = function(t) return { fg = t.overlay0 } end, link = 'FloatBorder' },
}

local PRESETS = { herdr = true, colorscheme = true }
local warned_preset = false

--- The preset in use: 'herdr' or 'colorscheme'.
function M.preset()
  local cfg = (vim.g.specforge or {}).ui
  local p = type(cfg) == 'table' and cfg.preset or 'herdr'
  if not PRESETS[p] then
    if not warned_preset then
      warned_preset = true
      vim.notify(string.format("SpecForge: unknown ui.preset %q; using 'colorscheme'.", tostring(p)),
        vim.log.levels.WARN)
    end
    return 'colorscheme'
  end
  return p
end

local function set_computed(name, build)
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

local function define()
  for _, s in ipairs(M.STYLES) do
    pcall(vim.api.nvim_set_hl, 0, s[1], { link = s[2], default = true })
  end
  set_computed(M.DIM, dim_attrs)
  local links = M.preset() ~= 'herdr' or not vim.o.termguicolors
  local tokens = M.TOKENS[vim.o.background == 'light' and 'light' or 'dark']
  for _, s in ipairs(M.NEW_STYLES) do
    set_computed(s.name, function()
      if not links then
        return s.herdr(tokens)
      elseif type(s.link) == 'function' then
        return s.link()
      end
      return { link = s.link }
    end)
  end
end

function M.setup()
  define()
  local group = vim.api.nvim_create_augroup('SpecForgeUI', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = define })
end

--- Apply marks to buf (lines and columns 0-based):
---   { line, col_start, col_end, group }      a range
---   { line, whole_line = true, group }        the whole line
--- Feature 019 adds two optional fields, alone or with the above:
---   bar = '▌' | '│', bar_group               inline virtual text at col 0
---                                             (never part of the buffer text)
---   band = true                               the question band (line highlight)
function M.apply(buf, marks)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  pcall(vim.api.nvim_buf_clear_namespace, buf, M.NS, 0, -1)
  for _, m in ipairs(marks or {}) do
    if m.bar then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, 0, {
        virt_text = { { m.bar, m.bar_group } },
        virt_text_pos = 'inline',
        priority = 200,
        strict = false,
        right_gravity = false,
      })
    end
    if m.band then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, 0,
        { line_hl_group = M.QUESTION, hl_eol = true, priority = 190, strict = false })
    end
    if m.whole_line and m.group then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, 0, { line_hl_group = m.group, priority = 200, strict = false })
    elseif m.group and m.col_end and m.col_end > m.col_start then
      pcall(vim.api.nvim_buf_set_extmark, buf, M.NS, m.line, m.col_start, {
        end_col = m.col_end,
        hl_group = m.group,
        priority = m.priority or 200,
        strict = false,
      })
    end
  end
end

--- marks with every line moved by `by`, appended to `into` (or a new list).
function M.shift(marks, by, into)
  into = into or {}
  for _, m in ipairs(marks or {}) do
    local c = vim.deepcopy(m)
    c.line = (c.line or 0) + by
    into[#into + 1] = c
  end
  return into
end

--- marks of line 0 as the dashboard's { col_start, col_end, group } triples,
--- moved right by `by` columns.
function M.cols(marks, by)
  local out = {}
  for _, m in ipairs(marks or {}) do
    if (m.line or 0) == 0 and m.group and m.col_end then
      out[#out + 1] = { m.col_start + (by or 0), m.col_end + (by or 0), m.group }
    end
  end
  return out
end

function M.state_group(state)
  return STATE_GROUP[state]
end

---------------------------------------------------------------------------
-- Feature 019: separators, wrapping, key hints (contracts/ui.md)
---------------------------------------------------------------------------

local function dw(s)
  return vim.fn.strdisplaywidth(s)
end

local RULE = '─'
local HEAD = '──── '

--- A separator line `──── <title> ───…` filling `width - 1` display cells,
--- and its marks (title in SpecForgeSection, rule characters in
--- SpecForgeRule). Narrow windows cut the title at a word with `…`, and
--- below 12 columns the line is the rule alone.
function M.separator(title, width)
  width = math.max(width or 80, 2)
  local full = width - 1
  if width < 12 then
    local line = string.rep(RULE, full)
    return line, { { line = 0, col_start = 0, col_end = #line, group = M.RULE } }
  end
  title = title or ''
  local room = full - dw(HEAD) - 1 -- the title and the space after it
  if dw(title) > room then
    local cut = vim.fn.strcharpart(title, 0, room - 1)
    local at = cut:match('^.*() ')
    if at and at > 1 then
      cut = cut:sub(1, at - 1)
    end
    cut = cut:gsub('%s+$', '')
    title = cut .. '…'
  end
  local line = HEAD .. title .. ' '
  local fill = math.max(full - dw(line), 0)
  line = line .. string.rep(RULE, fill)
  local t0 = #HEAD
  local t1 = t0 + #title
  return line, {
    { line = 0, col_start = 0, col_end = #HEAD - 1, group = M.RULE },
    { line = 0, col_start = t0, col_end = t1, group = M.SECTION },
    { line = 0, col_start = t1 + 1, col_end = #line, group = M.RULE },
  }
end

--- Append a separator part to `lines` / `marks`: an empty line before it
--- (unless opts.top, the list is empty or already ends in an empty line),
--- the separator, then one empty line. Returns the separator's line index
--- (1-based).
function M.section(lines, marks, title, width, opts)
  opts = opts or {}
  if not opts.top and #lines > 0 and lines[#lines] ~= '' then
    lines[#lines + 1] = ''
  end
  local line, smarks = M.separator(title, width)
  lines[#lines + 1] = line
  local at = #lines
  M.shift(smarks, at - 1, marks)
  lines[#lines + 1] = ''
  return at
end

--- Split `text` into lines that fit `width` display cells with their prefix:
--- `first` on the first line, `hang` (default first .. '  ') on the others.
--- Lines break at spaces, and a word longer than the room is split at the
--- room. Spacing inside a line is kept. Nothing is dropped: the words of the
--- output, joined, equal the words of `text`.
function M.wrap(text, width, first, hang)
  first = first or ''
  hang = hang or (first .. '  ')
  text = text or ''
  if text == '' then
    return { first }
  end
  if dw(first .. text) <= width then
    return { first .. text }
  end
  -- Tokens: { lead = <spaces before>, word = <word> }
  local tokens = {}
  local pos = 1
  local lead0 = text:match('^%s*')
  pos = #lead0 + 1
  local pending_lead = lead0
  while pos <= #text do
    local w = text:match('^%S+', pos)
    tokens[#tokens + 1] = { lead = pending_lead, word = w }
    pos = pos + #w
    pending_lead = text:match('^%s*', pos)
    pos = pos + #pending_lead
  end
  local out = {}
  local cur, prefix, empty = first, first, true
  local function room_for(p)
    return math.max(width - dw(p), 1)
  end
  local function flush()
    out[#out + 1] = cur
    prefix = hang
    cur, empty = hang, true
  end
  for i, t in ipairs(tokens) do
    local word = t.word
    local lead = (empty and (i == 1 and t.lead or '')) or t.lead
    if not empty and dw(cur .. lead .. word) > width then
      flush()
      lead = ''
    end
    -- A word longer than the room left is split at the room.
    while dw(cur .. lead .. word) > width do
      local room = width - dw(cur .. lead)
      if room <= 0 then
        if empty and lead == '' then
          room = 1
        else
          flush()
          lead = ''
          room = room_for(prefix)
        end
      end
      local head = ''
      local n = 0
      for k = 1, vim.fn.strchars(word) do
        local piece = vim.fn.strcharpart(word, 0, k)
        if dw(piece) > room then
          break
        end
        head, n = piece, k
      end
      if n == 0 then
        head, n = vim.fn.strcharpart(word, 0, 1), 1
      end
      cur = cur .. lead .. head
      word = vim.fn.strcharpart(word, n)
      empty = false
      flush()
      lead = ''
      if word == '' then
        break
      end
    end
    if word ~= '' then
      cur = cur .. lead .. word
      empty = false
    end
  end
  if not empty then
    out[#out + 1] = cur
  end
  return out
end

--- One action vocabulary for every view (contracts/ui.md, "ui.keys").
M.ACTIONS = {
  move = 'move', select = 'select', open = 'open', answer = 'answer', reply = 'reply', accept = 'accept',
  rule = 'rule', skip = 'skip', pane = 'pane', audit = 'audit', rules = 'rules', usage = 'usage', inbox = 'inbox',
  vocabulary = 'vocabulary', help = 'help', close = 'close', refresh = 'refresh', add = 'add',
  register_all = 'register all', discover = 'discover', remove = 'remove', new_feature = 'new feature',
  workspace = 'workspace', agent = 'agent', close_ws = 'close ws', edit_kind = 'kind', edit_reply = 'reply text',
  plan = 'continues plan', toggle = 'on/off', delete = 'delete', restore = 'restore starter',
  next_project = 'next project', all = 'all', auto_only = 'auto only', clear = 'clear', explain = 'explain',
  explain_again = 'explain again', brief = 'file brief', brief_again = 'new brief', next_part = 'next part',
  prev_part = 'previous part',
}

--- Each view's key hints, the single source of the hint lines and of the
--- help page's Keys part. Dashboard has two groups (two lines).
M.VIEW_KEYS = {
  Dashboard = {
    { { 'j/k', 'move' }, { 'Enter', 'open' }, { 'n', 'new_feature' }, { 'w', 'workspace' }, { 'A', 'agent' },
      { 'X', 'close_ws' }, { 'f', 'pane' } },
    { { 'i', 'inbox' }, { 'L', 'audit' }, { 'R', 'rules' }, { 'U', 'usage' }, { 'a', 'add' }, { 'D', 'register_all' },
      { 'd', 'discover' }, { 'r', 'refresh' }, { 'x', 'remove' }, { 'v', 'vocabulary' }, { '?', 'help' },
      { 'q', 'close' } },
  },
  Inbox = { { 'j/k', 'select' }, { '1-9', 'answer' }, { 't', 'reply' }, { 'y', 'accept' }, { 'm', 'rule' },
    { 's', 'skip' }, { 'f', 'pane' }, { 'L', 'audit' }, { 'q', 'close' } },
  Rules = { { 'j/k', 'move' }, { 'e', 'edit_kind' }, { 'r', 'edit_reply' }, { 'c', 'plan' }, { 't', 'toggle' },
    { 'D', 'delete' }, { 'S', 'restore' }, { 'q', 'close' } },
  Audit = { { 'p', 'next_project' }, { 'a', 'all' }, { 'A', 'auto_only' }, { 'm', 'rule' }, { 'q', 'close' } },
  Usage = { { 'r', 'refresh' }, { 'C', 'clear' }, { 'q', 'close' } },
  Vocabulary = { { 'j/k', 'move' }, { 'Enter', 'open' }, { 'q', 'close' } },
  Reader = { { 'K', 'explain' }, { 'gK', 'explain_again' }, { 'gs', 'brief' }, { 'gS', 'brief_again' } },
  Help = { { 'q', 'close' }, { ']]', 'next_part' }, { '[[', 'prev_part' } },
}
M.VIEW_ORDER = { 'Dashboard', 'Inbox', 'Rules', 'Audit', 'Usage', 'Vocabulary', 'Reader', 'Help' }

--- Every hint list of a view, flattened (Dashboard has two groups).
function M.view_keys(view)
  local v = M.VIEW_KEYS[view]
  if type(v[1][1]) == 'table' then
    local out = {}
    for _, g in ipairs(v) do
      vim.list_extend(out, g)
    end
    return out
  end
  return v
end

--- `[key] word` hints, two spaces apart, wrapped between hints only so
--- that each line fits `width`; `indent` starts every line. Returns lines
--- and marks ([key] in SpecForgeKey, the word in SpecForgeKeyAction).
function M.keys(list, width, indent)
  indent = indent or ''
  width = width or math.huge
  local lines, marks = {}, {}
  local cur, n = indent, 0
  for _, h in ipairs(list) do
    local key, id = h[1], h[2]
    local word = M.ACTIONS[id]
    assert(word, 'ui.keys: unknown action ' .. tostring(id))
    local hint = '[' .. key .. '] ' .. word
    local sep = n > 0 and '  ' or ''
    if n > 0 and dw(cur .. sep .. hint) > width then
      lines[#lines + 1] = cur
      cur, n, sep = indent, 0, ''
    end
    local at = #cur + #sep
    marks[#marks + 1] = { line = #lines, col_start = at, col_end = at + #key + 2, group = M.KEY }
    marks[#marks + 1] = { line = #lines, col_start = at + #key + 3, col_end = at + #hint, group = M.KEY_ACTION }
    cur = cur .. sep .. hint
    n = n + 1
  end
  if n > 0 then
    lines[#lines + 1] = cur
  end
  return lines, marks
end

--- One hint's text, `[key] word` (for single-line texts like the reader's).
--- Review 1 B4: `text` followed by key hints, `text · [a] add  [D] register
--- all`, and the marks {col_start, col_end, group} of the hints.
function M.with_keys(text, list)
  local hint, hm = M.keys(list, math.huge)
  local sep = text == '' and '' or ' · '
  local out, marks = text .. sep .. (hint[1] or ''), {}
  for _, m in ipairs(hm) do
    marks[#marks + 1] = { m.col_start + #text + #sep, m.col_end + #text + #sep, m.group }
  end
  return out, marks
end

--- The marks of the key hints that end a line SpecForge wrote (a message):
--- a run of `[key] word` with known action words after its last ` · ` or
--- `: `. Only that end is read, so agent text earlier in the line gets no
--- mark (FR-010).
function M.trailing_key_marks(text)
  local words = {}
  for _, w in pairs(M.ACTIONS) do
    words[#words + 1] = w
  end
  table.sort(words, function(a, b) return #a > #b end)
  local marks, pos = {}, #text
  while pos > 0 do
    local found
    for _, w in ipairs(words) do
      local s = pos - #w + 1
      if s > 1 and text:sub(s, pos) == w and text:sub(s - 1, s - 1) == ' ' then
        local key_end = s - 2
        local open = key_end > 0 and text:sub(1, key_end):match('.*()%[') or nil
        if open and text:sub(key_end, key_end) == ']' and not text:sub(open + 1, key_end - 1):find('[%s%[%]]') then
          found = { open, key_end, s, pos }
          break
        end
      end
    end
    if not found then
      break
    end
    table.insert(marks, 1, { found[1] - 1, found[2], M.KEY })
    table.insert(marks, 2, { found[3] - 1, found[4], M.KEY_ACTION })
    local before = found[1] - 1
    if text:sub(before - 1, before) == '  ' then
      pos = before - 2
    elseif text:sub(before - #' · ' + 1, before) == ' · ' or text:sub(before - 1, before) == ': ' then
      return marks
    else
      return {}
    end
  end
  return {}
end

function M.hint_text(list)
  local lines = M.keys(list, math.huge)
  return lines[1] or ''
end

--- A rule's id for display (Feature 019, R11): `S1 built-in` for the
--- built-in starter rule, with the tag in SpecForgeBuiltin. `r` is a rule
--- table or an id; a stored copy of a rule (an audit record, a decision)
--- or an id alone is checked against the shared list's S1. Marks are
--- relative to the text's start.
function M.rule_ref(r, list_key)
  local id = tostring((type(r) == 'table' and r.id or r) or '?')
  local list = list_key or (type(r) == 'table' and r.list) or nil
  local builtin = false
  if id == 'S1' and (list == nil or list == 'shared') then
    local rules = package.loaded['specforge.rules'] or require('specforge.rules')
    if type(r) == 'table' and r.made ~= nil then
      builtin = rules.is_builtin(vim.tbl_extend('force', r, { list = 'shared' }))
    else
      local ok, data = pcall(rules.read, 'shared')
      for _, x in ipairs(ok and type(data) == 'table' and data.rules or {}) do
        if x.id == 'S1' then
          builtin = rules.is_builtin(vim.tbl_extend('force', x, { list = 'shared' }))
        end
      end
    end
  end
  if builtin then
    return id .. ' built-in', { { line = 0, col_start = #id + 1, col_end = #id + 9, group = M.BUILTIN } }
  end
  return id, {}
end

--- Debounced re-render of `buf` when the width of its window changes
--- (research R6): WinResized / VimResized, 50 ms of quiet.
local resize_timers = {}
function M.on_resize(buf, render)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return
  end
  local group = vim.api.nvim_create_augroup('SpecForgeResize' .. buf, { clear = true })
  local function width()
    local win = vim.fn.bufwinid(buf)
    return win ~= -1 and vim.api.nvim_win_get_width(win) or nil
  end
  local seen = width()
  vim.api.nvim_create_autocmd({ 'WinResized', 'VimResized' }, {
    group = group,
    callback = function()
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      local t = resize_timers[buf]
      if not t then
        t = vim.uv.new_timer()
        resize_timers[buf] = t
      end
      t:stop()
      t:start(50, 0, vim.schedule_wrap(function()
        if not vim.api.nvim_buf_is_valid(buf) then
          return
        end
        local w = width()
        if w and w ~= seen then
          seen = w
          render()
        end
      end))
    end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      local t = resize_timers[buf]
      if t then
        t:stop()
        if not t:is_closing() then
          t:close()
        end
        resize_timers[buf] = nil
      end
      pcall(vim.api.nvim_del_augroup_by_id, group)
    end,
  })
end

--- Window-local options every SpecForge view sets (research R6): no soft
--- wrap, so global wrap / linebreak / showbreak change nothing.
function M.view_window(win)
  if win and win ~= -1 and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_option_value('wrap', false, { scope = 'local', win = win })
  end
end

---------------------------------------------------------------------------
-- The help page (`?`, Feature 019 R8)
---------------------------------------------------------------------------

-- The colour legend: { sample, group, meaning } rows (008 FR-003: each
-- colour repeats what its word already says). Samples are ASCII except the arrow.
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
  -- Review 1 N2: words without a colour are in the Words part only.
}

--- Feature 019's groups, one sample each, for the Colours part.
M.LEGEND_019 = {
  { 'Projects', 'SpecForgeSection', 'the title of a part, after ────' },
  { '────', 'SpecForgeRule', 'the line that splits a view into parts' },
  { '[t]', 'SpecForgeKey', 'a key you can press' },
  { 'reply', 'SpecForgeKeyAction', 'what that key does' },
  { 'specforge', 'SpecForgeProject', 'a registered project' },
  { '003-clarify', 'SpecForgeFeature', 'a feature with no live agent' },
  { 'Plan (plan.md)', 'SpecForgePhaseFile', "a feature's artifact rows" },
  { 'workspace "003"', 'SpecForgeWorkspace', 'the Herdr workspace of a feature' },
  { 'tab 2 "impl"', 'SpecForgeTab', 'the Herdr tab an agent runs in' },
  { 'claude', 'SpecForgePane', "the agent's name on its row" },
  { '▌', 'SpecForgeQuestionBar', "the left edge of the agent's question" },
  { '│ judge', 'SpecForgeJudge', 'the judge said this; where the judge runs' },
  { 'reason (derived):', 'SpecForgeJudgeLabel', "a label in the judge's words" },
  { '"Yes, continue"', 'SpecForgeReply', 'a reply that was sent' },
  { 'confirmed', 'SpecForgeOk', 'the agent took the reply' },
  { 'not confirmed', 'SpecForgeWarn', 'a warning: not confirmed, refused, OUTDATED, UNCERTAIN' },
  { 'built-in', 'SpecForgeBuiltin', 'the starter rule that ships with SpecForge' },
  { 'not registered', 'SpecForgeUnregistered', 'a worktree not registered yet' },
  { '╭─ Help ─╮', 'SpecForgeHelpBorder', "the help page's border and title" },
}

--- The quick start: four steps, the same words as the README's (U14).
M.QUICK_START = {
  'Register each project once: [a] in the dashboard, then type its folder; or [d], then type a parent folder to '
    .. 'find several. '
    .. 'Worktrees made outside SpecForge show dimmed under their project: [a] registers one, [D] all of them.',
  'Start each new feature with [n], then choose Start with agent. That choice shows once vim.g.specforge names your '
    .. "agent: agent = { kind = 'claude' } (or another kind Herdr knows).",
  'Come back to a feature with [w] (its workspace) or [A] (an agent; it opens the workspace first when there is none).',
  "Answer agents in the inbox: [i], then [t] reply, [y] accept the judge's proposal, or a number. Turn the judge on "
    .. 'per project in vim.g.specforge (show, or auto); save answers as reply rules with [m], see them with [R].',
}

--- The words the views use, and what they mean.
M.WORDS = {
  { 'complete', 'worktree, workspace and feature tag are all there' },
  { 'missing: …', 'what w would still create' },
  { '[by tag]', "placed by the workspace's feature tag, which n and w set" },
  { '[by branch]', "placed by the worktree's branch name" },
  { '[by current feature]', "placed by Spec Kit's current feature in that folder" },
  { 'observed 17 h ago', 'old data: the last read failed or a re-read is pending' },
  { 'a dimmed worktree', 'a worktree not registered yet: a registers it, D all of them' },
  { 'judge: off (project unknown)', 'the agent is outside every registered project, so no judge runs for it' },
  { 'judge: here / in the … tab', 'which SpecForge tab runs the judge for a project' },
  { 'S1 built-in', 'the starter rule; S in the rules view brings it back' },
  { 'Herdr: <name>', "the Herdr workspace's own name, when it differs from the feature" },
  { 'SpecForge model calls today', "SpecForge's own model calls today (not coding agents); U shows totals" },
}

--- Marks for every `[x]` in a SpecForge-written help line (never agent text).
local function key_marks(line, lnum, marks)
  local from = 1
  while true do
    local a, b = line:find('%[[^%]%s]+%]', from)
    if not a then
      break
    end
    marks[#marks + 1] = { line = lnum, col_start = a - 1, col_end = b, group = M.KEY }
    from = b + 1
  end
end

--- Each word of a sample in its style, not the gaps.
local function sample_marks(sample, group, col, lnum, marks)
  if group == M.QUESTION then
    marks[#marks + 1] = { line = lnum, col_start = col, col_end = col + #sample, group = group }
    return
  end
  local from = 1
  while true do
    local a, b = sample:find('%S+', from)
    if not a then
      break
    end
    marks[#marks + 1] = { line = lnum, col_start = col + a - 1, col_end = col + b, group = group }
    from = b + 1
  end
end

--- The help page: lines, marks and the separator line numbers (1-based).
function M.help(width)
  width = width or 84
  local lines, marks, rows = {}, {}, {}
  local kl, km = M.keys(M.VIEW_KEYS.Help, width)
  M.shift(km, 0, marks)
  vim.list_extend(lines, kl)
  local function part(title)
    rows[#rows + 1] = M.section(lines, marks, title, width)
  end
  part('Quick start')
  for i, step in ipairs(M.QUICK_START) do
    for _, l in ipairs(M.wrap(step, width - 1, tostring(i) .. '  ', '   ')) do
      lines[#lines + 1] = l
      key_marks(l, #lines - 1, marks)
    end
  end
  part('Keys')
  local namew = 0
  for _, v in ipairs(M.VIEW_ORDER) do
    namew = math.max(namew, #v)
  end
  for _, v in ipairs(M.VIEW_ORDER) do
    lines[#lines + 1] = v
    marks[#marks + 1] = { line = #lines - 1, col_start = 0, col_end = #v, group = M.SECTION }
    local groups = M.VIEW_KEYS[v]
    if type(groups[1][1]) ~= 'table' then
      groups = { groups }
    end
    for _, g in ipairs(groups) do
      local gl, gm = M.keys(g, width - 1, '  ')
      M.shift(gm, #lines, marks)
      vim.list_extend(lines, gl)
    end
  end
  part('Colours')
  local all = vim.list_extend(vim.deepcopy(M.LEGEND), M.LEGEND_019)
  local sw = 0
  for _, r in ipairs(all) do
    sw = math.max(sw, dw(r[1]))
  end
  for _, r in ipairs(all) do
    local pad = string.rep(' ', sw - dw(r[1]))
    local wrapped = M.wrap(r[3], width - 1, r[1] .. pad .. '   ', string.rep(' ', sw + 5))
    for i, l in ipairs(wrapped) do
      lines[#lines + 1] = l
      if i == 1 and r[2] then
        sample_marks(r[1], r[2], 0, #lines - 1, marks)
      end
    end
  end
  part('Words')
  local ww = 0
  for _, r in ipairs(M.WORDS) do
    ww = math.max(ww, dw(r[1]))
  end
  for _, r in ipairs(M.WORDS) do
    local pad = string.rep(' ', ww - dw(r[1]))
    for _, l in ipairs(M.wrap(r[2], width - 1, r[1] .. pad .. '   ', string.rep(' ', ww + 5))) do
      lines[#lines + 1] = l
    end
  end
  return lines, marks, rows
end

return M
