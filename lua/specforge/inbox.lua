-- The Human Inbox (Feature 006). Every agent Herdr reports as blocked
-- becomes an item; its question is read from the pane's screen by the
-- adapter chosen for the agent kind (contracts/adapter.md). The developer
-- answers from the inbox view (specforge://inbox): after one confirmation,
-- fresh checks (same episode, same question; research R3), an `authorized`
-- audit record and the validated steps (R6), the answer goes to that one
-- pane through pane.send_input behind the 005 action token. A delivery
-- watch then records whether the agent took it (R8). Never retried, never
-- answered automatically. Agent text is untrusted: sanitized for display,
-- and only the question and choices are ever stored (by specforge.audit).
-- The only vendor name here is the default adapter mapping below.
-- Feature 007 adds waiting items: an agent Herdr reports as idle or done
-- whose screen asks something (research R2, R3). The developer replies with
-- one line (t), or accepts the continue policy's proposal (y); the
-- specforge.policy module may also send the project's fixed reply through
-- the same path (send_reply: fresh checks, `authorized` record first, then
-- the send and the delivery watch). Items and watches outlive the views, so
-- specforge.watch can feed update() while the dashboard is closed (R5).
-- Feature 018 (specs/018-judge-and-rules-correctness): a rules change
-- judges the covered waiting items again once (rejudge); `m` holds its item
-- against that, and after a save offers "Send '<reply>' … now?" through the
-- developer-reply path; an item that loses its placement loses its judge
-- mark; the judge gets the adapter's input box reading as a fact.
-- Feature 019 (specs/019-readable-ui-and-help): the view is split into
-- parts (Question / Blocked, Judge, Agent output) under separators; the
-- agent's whole last message (`turn`, display only) is the question band;
-- the judge's lines wrap and are never cut. Follows (research R10): a
-- Neovim that does not hold a project's judge lock follows that project's
-- finished turns through the holder's `decision` records, and lists a turn
-- the holder found asking (`shared`), with every key working through the
-- same send checks. A follower never judges or sends automatically.
local uv = vim.uv
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')
local audit = require('specforge.audit')
local ui = require('specforge.ui')

local M = {}

M.DEFAULT_ADAPTERS = { claude = 'claude' }
M.MAX_CHOICES = 9
M.MAX_STEPS = 4
M.MAX_STEP_TEXT = 2000
M.TICK_MS = 1000
M.PROMPT_MAX = 70
M.CONTEXT_WIDTH = 200
M.REREAD_MS = 1000 -- Feature 007: the second read of a finished turn (R3)
local SAFE_KEYS = {
  Enter = true, Esc = true, Tab = true, Up = true, Down = true, Left = true, Right = true, Space = true,
  Backspace = true,
}
local UNREAD = 'question could not be read · ' .. ui.hint_text({ { 'f', 'pane' } })

local I = {
  items = {}, -- episode key -> item (blocked or waiting)
  hidden = {}, -- Feature 007: waiting episode key -> record not (yet) seen asking
  last_state = {}, -- Feature 007: pane_id -> {state, marker} of the last update (R2)
  watches = {}, -- pane_id -> delivery watch (R8)
  listeners = {}, -- name -> fn, called after every change
  active = false, -- the dashboard is open and feeds update() (not the watcher)
  gen = 0, -- bumped by stop(); late callbacks compare it
  timer = nil, -- the 1-second re-read timer
  sending = false, -- an answer is being checked or sent
  rules_off = nil, -- Feature 018: removes the rules change listener
  -- Feature 019 (R10): turns this Neovim follows because another Neovim
  -- judges their project. pane_id -> {pane_id, completion, project, since,
  -- rec, rec_id}. Memory only.
  follows = {},
  follow_watch = nil, -- the audit folder watch while follows exist
}
M._state = I

---------------------------------------------------------------------------
-- Configuration and adapters (T007)
---------------------------------------------------------------------------

local function positive(n, default)
  n = tonumber(n)
  if n and n > 0 and n == math.floor(n) then
    return n
  end
  return default
end

--- vim.g.specforge.inbox, with defaults.
function M.config()
  local g = type(vim.g.specforge) == 'table' and vim.g.specforge.inbox or nil
  g = type(g) == 'table' and g or {}
  local adapters = vim.deepcopy(M.DEFAULT_ADAPTERS)
  if type(g.adapters) == 'table' then
    for k, v in pairs(g.adapters) do
      adapters[k] = v
    end
  end
  return {
    adapters = adapters,
    confirm_ms = positive(g.confirm_ms, 10000),
    context_lines = positive(g.context_lines, 15), -- 40 before dogfooding F6
    question_lines = positive(g.question_lines, 40), -- Feature 019: the band's height (R5)
  }
end

local function adapter_shape(a)
  return type(a) == 'table' and type(a.name) == 'string' and type(a.read) == 'function'
    and type(a.deliver) == 'function'
end

--- The adapter for an agent kind, and a reason when it fell back to generic.
function M.adapter_for(kind)
  local generic = require('specforge.adapters.generic')
  local v = M.config().adapters[kind]
  if v == nil or v == false then
    return generic, nil
  end
  if type(v) ~= 'string' or v == '' then
    return generic, 'the adapter setting for ' .. agents.sanitize(kind) .. ' is not a name'
  end
  -- A preset is a module shipped in lua/specforge/adapters/; any other
  -- name is the developer's own module.
  local preset = v:match('^[%w_]+$')
    and #vim.api.nvim_get_runtime_file('lua/specforge/adapters/' .. v .. '.lua', false) > 0
  local mod = preset and ('specforge.adapters.' .. v) or v
  local ok, a = pcall(require, mod)
  if not ok then
    return generic, 'adapter ' .. agents.sanitize(v) .. ' could not be loaded'
  end
  if not adapter_shape(a) then
    return generic, 'adapter ' .. agents.sanitize(v) .. ' does not have the adapter shape'
  end
  return a, nil
end

local function not_understood()
  return { understood = false, question = '', choices = {}, free_text = false }
end

--- Call adapter.read safely and normalize its result. Returns the parse
--- (raw text; display() sanitizes it) and a reason when the adapter failed.
function M.safe_read(adapter, lines)
  local ok, p = pcall(adapter.read, lines)
  local name = agents.sanitize(adapter.name)
  if not ok then
    return not_understood(), 'adapter ' .. name .. ' failed'
  end
  if type(p) ~= 'table' or type(p.understood) ~= 'boolean' then
    return not_understood(), 'adapter ' .. name .. ' returned an invalid result'
  end
  if not p.understood then
    return not_understood()
  end
  if type(p.question) ~= 'string' or type(p.choices) ~= 'table' then
    return not_understood(), 'adapter ' .. name .. ' returned an invalid result'
  end
  local choices = {}
  for i, c in ipairs(p.choices) do
    if i > M.MAX_CHOICES then
      break
    end
    local id = type(c) == 'table' and (type(c.id) == 'number' and tostring(c.id) or c.id) or nil
    if type(c) ~= 'table' or type(c.label) ~= 'string' or type(id) ~= 'string' then
      return not_understood(), 'adapter ' .. name .. ' returned an invalid result'
    end
    choices[i] = { label = c.label, id = id }
  end
  local free = type(p.free_text) == 'table' and { multiline = false } or false
  return { understood = true, question = p.question, choices = choices, free_text = free }
end

--- The parse as shown: question lines and choice labels sanitized.
function M.display(parse)
  local q = {}
  for _, l in ipairs(vim.split(parse.question or '', '\n', { plain = true })) do
    local s = agents.sanitize(l, M.MAX_QUESTION_CHARS)
    if s ~= '' then
      q[#q + 1] = s
    end
  end
  local cs = {}
  for i, c in ipairs(parse.choices or {}) do
    cs[i] = agents.sanitize(c.label)
  end
  return q, cs
end

--- Validate an adapter's delivery steps (R6). true, or nil and a reason.
function M.check_steps(steps)
  local unsafe = 'adapter produced unsafe input'
  if type(steps) ~= 'table' or #steps == 0 or #steps > M.MAX_STEPS then
    return nil, unsafe
  end
  for _, s in ipairs(steps) do
    if type(s) ~= 'table' or (s.text == nil and s.keys == nil) then
      return nil, unsafe
    end
    if s.text ~= nil and (type(s.text) ~= 'string' or s.text:find('%c') or #s.text > M.MAX_STEP_TEXT
        -- C1 controls and the Unicode line and paragraph separators
        -- (Review 1 N2).
        or s.text:find('\194[\128-\159]') or s.text:find('\226\128[\168\169]')) then
      return nil, unsafe
    end
    -- A step that sends nothing (Review 1 N5).
    local has_keys = type(s.keys) == 'table' and #s.keys > 0
    if not has_keys and (s.text == nil or s.text == '') then
      return nil, unsafe
    end
    if s.keys ~= nil then
      if type(s.keys) ~= 'table' or not vim.islist(s.keys) then
        return nil, unsafe
      end
      for _, k in ipairs(s.keys) do
        if type(k) ~= 'string' or not (SAFE_KEYS[k] or k:match('^%d$') or k:match('^%a$')) then
          return nil, unsafe
        end
      end
    end
  end
  return true
end

--- SHA-256 of the question and choice labels, whitespace collapsed (R3).
function M.fingerprint(parse)
  local parts = { parse.question or '' }
  for _, c in ipairs(parse.choices or {}) do
    parts[#parts + 1] = c.label
  end
  local s = table.concat(parts, '\n'):gsub('%s+', ' ')
  return vim.fn.sha256(vim.trim(s))
end

---------------------------------------------------------------------------
-- Waiting agents (Feature 007, specs/007-waiting-agents/contracts/adapter.md)
---------------------------------------------------------------------------

M.MAX_QUESTION_LINES = 6
M.MAX_QUESTION_CHARS = 500

local function not_waiting()
  return { waiting = false, question = '' }
end

--- Call the adapter's read_waiting (or the generic one) safely. A failure
--- or a result of the wrong shape is "not waiting": a broken adapter never
--- interrupts the developer. The question is sanitized per line, at most 6
--- lines and 500 characters.
function M.safe_read_waiting(adapter, lines)
  local fn = type(adapter) == 'table' and adapter.read_waiting
  if type(fn) ~= 'function' then
    fn = require('specforge.adapters.generic').read_waiting
  end
  -- Escape sequences out first (Herdr strips ANSI colours, not every
  -- escape an agent may print), so a question cannot hide behind one.
  local clean = {}
  for i, l in ipairs(lines) do
    clean[i] = audit.clean(l)
  end
  local ok, p = pcall(fn, clean)
  -- Feature 019 (research R5): the agent's last message, for the band
  -- only (each line sanitized; display, never stored or fingerprinted).
  local turn
  if ok and type(p) == 'table' and type(p.turn) == 'table' then
    turn = {}
    for _, l in ipairs(p.turn) do
      if type(l) == 'string' then
        -- Spacing kept (an options table stays aligned); no control
        -- characters (the lines went through audit.clean above).
        local t = l:gsub('[%z\1-\31\127]', ''):gsub('%s+$', '')
        if vim.fn.strchars(t) > M.MAX_QUESTION_CHARS then
          t = vim.fn.strcharpart(t, 0, M.MAX_QUESTION_CHARS - 1) .. '…'
        end
        turn[#turn + 1] = t
      end
    end
    while #turn > 0 and turn[#turn] == '' do
      table.remove(turn)
    end
    turn = #turn > 0 and turn or nil
  end
  local function no()
    local r = not_waiting()
    r.turn = turn
    return r
  end
  if not ok or type(p) ~= 'table' or type(p.waiting) ~= 'boolean' or not p.waiting then
    return no()
  end
  if type(p.question) ~= 'string' then
    return no()
  end
  local q = {}
  for _, l in ipairs(vim.split(p.question, '\n', { plain = true })) do
    local s = agents.sanitize(l, M.MAX_QUESTION_CHARS)
    if s ~= '' then
      q[#q + 1] = s
    end
  end
  q = vim.list_slice(q, math.max(1, #q - M.MAX_QUESTION_LINES + 1))
  local question = table.concat(q, '\n')
  if question == '' then
    return no()
  end
  if vim.fn.strchars(question) > M.MAX_QUESTION_CHARS then
    question = vim.fn.strcharpart(question, 0, M.MAX_QUESTION_CHARS - 1) .. '…'
  end
  return { waiting = true, question = question, turn = turn }
end

--- The delivery steps of a reply: steps, or nil and 'adapter_error' or
--- 'unsafe_input' (the 006 step rules apply unchanged).
function M.reply_steps(adapter, wparse, text)
  local fn = type(adapter) == 'table' and adapter.deliver_reply
  if type(fn) ~= 'function' then
    fn = require('specforge.adapters.generic').deliver_reply
  end
  local ok, steps = pcall(fn, wparse, text)
  if not ok or steps == nil then
    return nil, 'adapter_error'
  end
  if not M.check_steps(steps) then
    return nil, 'unsafe_input'
  end
  return steps
end

--- SHA-256 of the waiting question, whitespace collapsed. Feature 019:
--- only `question` counts, never `turn` (the band's lines are display only).
function M.waiting_fingerprint(wparse)
  local s = (wparse and wparse.question or ''):gsub('%s+', ' ')
  return vim.fn.sha256(vim.trim(s))
end

---------------------------------------------------------------------------
-- Items (T011)
---------------------------------------------------------------------------

local function episode_key(v)
  return table.concat({ v.pane_id, v.terminal_id or '', v.kind or '', v.session or '', tostring(v.seq or 0) }, '|')
end
M._episode_key = episode_key

local function changed()
  for _, fn in pairs(I.listeners) do
    pcall(fn)
  end
end

--- Run fn after every change of the items (redraws). One per name.
function M.on_change(name, fn)
  I.listeners[name] = fn
end

local function split_screen(text)
  local lines = vim.split(text or '', '\n', { plain = true })
  for i, l in ipairs(lines) do
    lines[i] = l:gsub('\r$', '')
  end
  return lines
end

--- Parse a freshly read screen into the item. Clears a skip when the
--- question changed.
local function apply_screen(it, text)
  local parse, why = M.safe_read(it.adapter, split_screen(text))
  local fp = M.fingerprint(parse)
  local was = it.fingerprint
  if was and fp ~= was then
    it.skipped = false
  end
  it.parse, it.fingerprint, it.read_error, it.adapter_failed = parse, fp, nil, why
  return fp ~= was
end

local function read_item(it)
  if it.reading then
    return
  end
  it.reading = true
  local gen = I.gen
  herdr.read_pane(it.pane_id, 'visible', nil, function(err, text)
    it.reading = false
    if I.gen ~= gen or I.items[it.key] ~= it then
      return
    end
    if err then
      -- Keep an earlier parse: a read that fails once (a tick while Herdr
      -- reconnects) does not make a readable question unreadable.
      if not it.parse then
        it.parse, it.read_error = not_understood(), true
        it.fingerprint = M.fingerprint(it.parse)
        changed()
      end
      return
    end
    if apply_screen(it, text) then
      changed()
    end
  end)
end

local function stop_tick()
  if I.timer then
    if not I.timer:is_closing() then
      I.timer:stop()
      I.timer:close()
    end
    I.timer = nil
  end
end

local function tick()
  if not I.active or not next(I.items) then
    return stop_tick()
  end
  for _, it in pairs(I.items) do
    if it.type ~= 'waiting' then -- a waiting item is read when its turn ends (R3)
      read_item(it)
    end
  end
  changed() -- the waiting times move on
end

--- R5: re-read every blocked screen once a second while the dashboard is
--- open and items exist; Herdr sends no event when only a screen changes.
local function ensure_tick()
  if I.active and next(I.items) then
    if not I.timer then
      I.timer = uv.new_timer()
      I.timer:start(M.TICK_MS, M.TICK_MS, function()
        vim.schedule(tick)
      end)
    end
  else
    stop_tick()
  end
end

local finish_watch -- forward

--- R8: an episode that changed, or a pane no longer blocked, confirms.
--- Feature 007: a waiting pane that works, blocks, ends or finishes a new
--- turn (another completion marker) confirms a reply.
local function check_watches(views, waiting_keys)
  local blocked = {}
  for _, v in ipairs(views) do
    if v.state == 'blocked' then
      blocked[v.pane_id] = episode_key(v)
    end
  end
  for pane_id, w in pairs(I.watches) do
    local now = w.waiting and waiting_keys[pane_id] or blocked[pane_id]
    if now ~= w.key then
      finish_watch(w, 'confirmed')
    end
  end
end

--- The key of a waiting episode (data model): blocked items keep 006's.
local function waiting_key(v, marker)
  return table.concat({ v.pane_id, v.terminal_id or '', v.kind or '', v.session or 'none', 'c' .. tostring(marker) },
    '|')
end
M._waiting_key = waiting_key

--- The completion marker of an idle or done view (R2): Herdr's
--- completion_seq, or else the seq of the update in which the pane was
--- first seen idle or done after any other state.
local function marker_for(v)
  if v.completion then
    return v.completion
  end
  local last = I.last_state[v.pane_id]
  if last and (last.state == 'idle' or last.state == 'done') and last.marker then
    return last.marker
  end
  return v.seq or 0
end

--- The placement fields of an item (004 placement, 005 checkout).
local function place_item(it, v, pl)
  -- Feature 018 (FR-014, D3): an item that loses its placement, or moves
  -- to another project, loses the judge's mark made for the old one. A
  -- judge call still running is dropped by decide_item (mode off).
  local had = it.placed
  if had and (had.project ~= pl.project or (had.main and pl.main and had.main ~= pl.main)) then
    it.decision, it.judge_mode, it.rejudge_hold, it.rejudge_due = nil, nil, nil, nil
  end
  it.placed = { project = pl.project, main = pl.main }
  it.project, it.feature = pl.project, pl.feature or 'feature unknown'
  it.feature_id, it.workspace, it.main = pl.feature, pl.project, pl.main
  it.agent_name = v.name
end

--- The judge module when the item's project has the judge on (Feature 007
--- amendment) and this Neovim runs the judge (Feature 014 D3: one judge
--- across SpecForge Neovims), or nil.
local became_holder, late_follow -- forward (Feature 019)

--- Feature 019 (R10): a second value 'elsewhere' when the project's judge
--- runs in another Neovim, so the turn can be followed.
local function judge_on(rec)
  local ok, policy = pcall(require, 'specforge.policy')
  if ok and policy.mode_for(rec.project, rec.main) ~= 'off' then
    local mine, holder = require('specforge.judgelock').acquire(rec.main or rec.project)
    if not mine then
      audit.debug('judge left to the SpecForge Neovim with PID ' .. tostring(holder) .. ', ' .. tostring(rec.key))
      return nil, 'elsewhere'
    end
    became_holder(rec.main or rec.project)
    return policy
  end
end

local function list_rec(rec)
  if I.items[rec.key] ~= rec then
    I.hidden[rec.key] = nil
    I.items[rec.key] = rec
    ensure_tick()
  end
  changed()
end

local function hide_rec(rec)
  if I.items[rec.key] == rec then
    I.items[rec.key] = nil
    I.hidden[rec.key] = rec -- kept, so the same turn is not read again
  end
  changed()
end

local function set_wparse(rec, wp)
  rec.wparse, rec.fingerprint = wp, M.waiting_fingerprint(wp)
end

---------------------------------------------------------------------------
-- Feature 019 (research R10, contracts/judge-sharing.md): following the
-- Neovim that judges a project. A finished turn of a project whose judge
-- runs elsewhere is followed through the holder's audit records: a
-- `decision` record of that turn, with its question still on the screen,
-- lists the item with the holder's decision (the restore path). A
-- follower never judges, never sends automatically and writes no record.
---------------------------------------------------------------------------

local follow_main = function(f)
  return f.rec.main or f.rec.project
end

local stop_follow_watch -- forward

local function end_follow(f)
  if I.follows[f.pane_id] == f then
    I.follows[f.pane_id] = nil
  end
  if not next(I.follows) then
    stop_follow_watch()
  end
end

--- Check one follow against the audit records (and the screen).
local function check_follow(f)
  local rec = f.rec
  if I.follows[f.pane_id] ~= f then
    return
  end
  if I.items[rec.key] ~= rec and I.hidden[rec.key] ~= rec then
    return end_follow(f)
  end
  f.checked_at = uv.now()
  local h = audit.history(rec.project, { terminal_id = rec.terminal_id, session = rec.session })
  local d = h.decided[f.completion]
  if d == true or h.dev_replied[f.completion] then
    return end_follow(f) -- sent by the judge, or answered in some tab
  end
  if type(d) == 'table' and type(d.judge) == 'table' and d.judge.outcome == 'not_waiting' then
    return end_follow(f) -- the holder's judge did not list this turn
  end
  -- (A `failed` record stays pending: the holder judges the turn again
  -- after a restart, Review 1 L2.)
  if type(d) ~= 'table' or type(d.judge) ~= 'table' or (d.judge.outcome ~= 'proposed' and d.judge.outcome ~= 'asked') then
    return -- nothing decided yet: stays pending
  end
  if f.rec_id == d.id or f.reading then
    return
  end
  f.reading = true
  local gen = I.gen
  herdr.read_pane(rec.pane_id, 'visible', nil, function(err, text)
    f.reading = false
    if I.gen ~= gen or I.follows[f.pane_id] ~= f or err then
      return
    end
    local lines = split_screen(text)
    -- Review 1 L1: the holder's judge found no question text on the screen
    -- (`question not read` there): listed the same way here.
    local unread = (d.question or '') == '' and d.judge.reason_code == 'question_not_found'
    if not unread and not M.on_screen(d.question, lines) then
      return -- the question is not on the screen (any more): nothing shown
    end
    f.rec_id = d.id
    if not (rec.wparse and rec.wparse.waiting and rec.wparse.source == 'adapter') then
      local wp = M.safe_read_waiting(rec.adapter, lines)
      set_wparse(rec, { waiting = true, question = d.question, source = 'judge', turn = wp.turn })
    end
    rec.shared = true
    rec.judge_name = d.judge.judge or rec.judge_name
    list_rec(rec)
    local okp, policy = pcall(require, 'specforge.policy')
    if okp then
      policy.restore(rec, d)
    end
  end)
end
M._check_follow = check_follow

local function check_follows(key)
  for _, f in pairs(vim.deepcopy(vim.tbl_keys(I.follows))) do
    local fo = I.follows[f]
    if fo and (key == nil or require('specforge.registry').key(fo.rec.project) == key) then
      check_follow(fo)
    end
  end
end

stop_follow_watch = function()
  local w = I.follow_watch
  I.follow_watch = nil
  if not w then
    return
  end
  for _, h in ipairs({ w.event, w.debounce, w.poll }) do
    if h and not h:is_closing() then
      pcall(function()
        h:stop()
      end)
      h:close()
    end
  end
end

--- The audit folder watch (200 ms debounce, only the changed project's
--- follows are checked) and a 3 s fallback check, while follows exist.
local function ensure_follow_watch()
  if I.follow_watch or not next(I.follows) then
    return
  end
  local w = { debounce = uv.new_timer(), poll = uv.new_timer(), event = uv.new_fs_event(), keys = {} }
  I.follow_watch = w
  local gen = I.gen
  if w.event then
    pcall(function()
      w.event:start(audit.dir(), {}, function(_, name)
        local key = type(name) == 'string' and name:match('^(.*)%.jsonl$')
        w.keys[key or true] = true
        w.debounce:stop()
        w.debounce:start(200, 0, vim.schedule_wrap(function()
          if I.follow_watch ~= w or I.gen ~= gen then
            return
          end
          local keys = w.keys
          w.keys = {}
          if keys[true] then
            return check_follows(nil)
          end
          for k in pairs(keys) do
            check_follows(k)
          end
        end))
      end)
    end)
  end
  w.poll:start(3000, 3000, vim.schedule_wrap(function()
    if I.follow_watch ~= w or I.gen ~= gen then
      return
    end
    local now = uv.now()
    for _, f in pairs(I.follows) do
      if now - (f.checked_at or 0) >= 2900 then
        check_follow(f)
      end
    end
  end))
end

--- Follow a finished turn whose project's judge runs elsewhere.
local function follow(rec)
  local f = I.follows[rec.pane_id]
  if f and f.rec == rec then
    return check_follow(f)
  end
  f = { pane_id = rec.pane_id, completion = rec.completion, project = rec.main or rec.project, since = uv.now(),
    rec = rec }
  I.follows[rec.pane_id] = f
  ensure_follow_watch()
  check_follow(f)
end
M._follow = follow

--- A turn placed late in a project (registry not yet synced): follow it
--- when that project's judge runs elsewhere.
late_follow = function(rec)
  local _, why = judge_on(rec)
  if why == 'elsewhere' then
    follow(rec)
  end
end

--- This Neovim took `main`'s judge lock (spec User Story 4, scenario 7):
--- its pending follows of that project end, and a shared item stays listed
--- with its decision as a restored one (its turn is never judged again).
became_holder = function(main)
  for _, f in pairs(vim.deepcopy(vim.tbl_keys(I.follows))) do
    local fo = I.follows[f]
    if fo and follow_main(fo) == main then
      fo.rec.shared = false
      end_follow(fo)
    end
  end
end

--- R13: judge one finished turn, once. The item is listed at once when the
--- adapter read a question; otherwise the judge's answer decides.
local rejudge_after -- forward

local function judge_rec(policy, rec, lines, wp)
  if rec.judged then
    return
  end
  rec.judged, rec.screen_hint = true, wp
  local gen = I.gen
  if wp.waiting then
    set_wparse(rec, wp)
    rec.decision = 'pending'
    list_rec(rec)
  end
  policy.judge_turn(rec, lines, wp, function(result)
    vim.schedule(function()
      rejudge_after(rec) -- Feature 018: a rules change that came meanwhile
    end)
    if I.gen ~= gen or (I.items[rec.key] ~= rec and I.hidden[rec.key] ~= rec) then
      audit.debug('judgement dropped: item gone or watcher restarted, ' .. tostring(rec.key))
      return
    end
    if result == nil then -- no judge after all: the adapter's reading stands
      rec.decision = nil
      return changed()
    end
    rec.judge_name = result.judge or rec.judge_name
    if result.status == 'restored' then
      local rj = result.record and type(result.record.judge) == 'table' and result.record.judge or {}
      if rj.outcome == 'not_waiting' then
        rec.decision = nil -- read before a restart and not listed: stays so
        return hide_rec(rec)
      end
      -- Decided before a restart: listed with what was decided (D2).
      local q = result.record and result.record.question
      if not wp.waiting and type(q) == 'string' and M.on_screen(q, lines) then
        set_wparse(rec, { waiting = true, question = q, source = 'judge', turn = wp.turn })
      end
      if rec.wparse and rec.wparse.waiting then
        list_rec(rec)
        return policy.restore(rec, result.record)
      end
      rec.decision = nil
      audit.debug('restore found no decision to show, ' .. tostring(rec.key))
      return hide_rec(rec)
    end
    if result.status == 'ok' and not result.waiting then
      rec.decision = nil -- not asking: no item; the audit keeps why
      policy.record_unlisted(rec, result)
      return hide_rec(rec)
    end
    if result.status == 'ok' then
      if M.judge_question_ok(result.question) and M.on_screen(result.question, lines) then
        set_wparse(rec, { waiting = true, question = result.question, source = 'judge', turn = wp.turn })
      else
        set_wparse(rec, { waiting = true, question = '', source = 'judge', turn = wp.turn })
        result.question_found = false
      end
      list_rec(rec)
    elseif not wp.waiting then
      -- Invalid, error or time-out, and the adapter read nothing: not
      -- listed; the audit keeps why.
      return policy.record_unlisted(rec, result)
    end
    policy.decide_item(rec, result)
  end)
end

--- Read a finished turn's screen (R3): at most two reads, 1 s apart. A
--- record that asks becomes a visible item. With the judge on (R13), the
--- judge reads the turn once: the first screen when the adapter read a
--- question there, otherwise the second.
local function read_waiting_rec(rec)
  rec.reads = (rec.reads or 0) + 1
  rec.reading = true
  local gen = I.gen
  herdr.read_pane(rec.pane_id, 'visible', nil, function(err, text)
    rec.reading = false
    if I.gen ~= gen or I.hidden[rec.key] ~= rec then
      return
    end
    local lines = not err and split_screen(text) or nil
    local wp = lines and M.safe_read_waiting(rec.adapter, lines) or nil
    local policy, why
    if lines then
      policy, why = judge_on(rec)
    end
    if policy then
      wp.source = 'adapter'
      if wp.waiting or rec.reads >= 2 then
        return judge_rec(policy, rec, lines, wp)
      end
    elseif wp and wp.waiting then
      wp.source = 'adapter'
      set_wparse(rec, wp)
      list_rec(rec)
      if why == 'elsewhere' then
        follow(rec) -- Feature 019: the holder's decision for this turn, too
      end
      return
    elseif why == 'elsewhere' then
      -- Feature 019 (R10): the holder judges this turn; follow it.
      return follow(rec)
    end
    if rec.reads < 2 then
      vim.defer_fn(function()
        if I.gen == gen and I.hidden[rec.key] == rec then
          read_waiting_rec(rec)
        end
      end, M.REREAD_MS)
    end
  end)
end

--- Feature 018 (research R3): judge a listed waiting item again after a
--- rules change. Skipped when the item is not listed, watched after a
--- send, mid-send, held by `m` for this turn, already answered by the
--- developer, or not judged here. A judge call still running makes the
--- change due: one more re-judge follows it, never two in parallel. The
--- pane is read once; the turn must still be the same (same completion,
--- the question still on the screen). Returns true when a re-judge
--- started or is due.
function M.rejudge(it, cause)
  if not it or I.items[it.key] ~= it or it.type ~= 'waiting' then
    return false
  end
  local w = I.watches[it.pane_id]
  if (w and w.key == it.key) or it.developer_replied then
    return false
  end
  if it.rejudge_hold ~= nil and it.rejudge_hold == it.completion then
    return false
  end
  local policy = judge_on(it)
  if not policy then
    return false
  end
  -- Review 1 L2: a send in progress (of any item) makes the change due;
  -- it is judged once the send ends (sends_ended), never lost.
  if I.sending or it.decision == 'pending' or it.rejudging then
    it.rejudge_due = cause
    return true
  end
  local prev, completion, gen = it.decision, it.completion, I.gen
  it.decision, it.rejudging = 'pending', true
  changed()
  local function keep()
    it.rejudging = false
    if it.decision == 'pending' then
      it.decision = prev
    end
    changed()
    rejudge_after(it)
  end
  herdr.read_pane(it.pane_id, 'visible', nil, function(err, text)
    if I.gen ~= gen then
      return
    end
    local lines = not err and split_screen(text) or nil
    if not lines or I.items[it.key] ~= it or it.completion ~= completion
      or not M.on_screen(it.wparse and it.wparse.question, lines) then
      return keep() -- the turn changed: the normal update path handles it
    end
    local wp = M.safe_read_waiting(it.adapter, lines)
    wp.source = 'adapter'
    policy.judge_turn(it, lines, wp, function(result)
      it.rejudging = false
      if I.gen ~= gen or I.items[it.key] ~= it then
        return
      end
      if result == nil or result.status == 'restored' or (result.status == 'ok' and not result.waiting) then
        -- No judge after all, or "not asking" for a turn that did not change.
        it.decision = prev
        changed()
        return rejudge_after(it)
      end
      it.judge_name = result.judge or it.judge_name
      if result.status == 'ok' then
        if M.judge_question_ok(result.question) and M.on_screen(result.question, lines) then
          set_wparse(it, { waiting = true, question = result.question, source = 'judge', turn = wp.turn })
        else
          result.question_found = false
        end
      end
      policy.decide_item(it, result)
      rejudge_after(it)
    end, { rejudge = cause })
  end)
  return true
end

--- After a judge call of `it` ends: the one re-judge that became due. The
--- policy also calls it once a decision is recorded (an automatic reply's
--- fresh checks may end in "ask" after the judge call ended).
rejudge_after = function(it)
  local due = it.rejudge_due
  if due and not I.sending and I.items[it.key] == it and it.decision ~= 'pending' and not it.rejudging then
    it.rejudge_due = nil
    M.rejudge(it, due)
  end
end
M._rejudge_after = function(it)
  rejudge_after(it)
end

--- Review 1 L2: once a send ends, the re-judges that became due meanwhile.
local function sends_ended()
  local gen = I.gen
  vim.schedule(function()
    if I.gen ~= gen or I.sending then
      return
    end
    for _, it in pairs(vim.deepcopy(vim.tbl_keys(I.items))) do
      local item = I.items[it]
      if item and item.rejudge_due then
        rejudge_after(item)
      end
    end
  end)
end

--- Feed the agent views of a confirmed snapshot. placement: pane_id ->
--- {project = checkout path or nil, feature = id or nil, main = the main
--- checkout or nil}. opts.background: fed by specforge.watch while the
--- dashboard is closed (no 1-second re-reads then).
function M.update(views, placement, opts)
  I.active = not (opts and opts.background)
  -- Feature 018 (R3): rules changes judge waiting items again, in the
  -- Neovim that feeds the inbox (and holds the judge lock).
  local rules = require('specforge.rules')
  if not I.rules_off then
    I.rules_off = rules.on_change(function(key, info)
      local ok, policy = pcall(require, 'specforge.policy')
      if ok then
        policy.rules_changed(key, info)
      end
    end)
  end
  rules.watch()
  placement = placement or {}
  local now = uv.now()
  local present, by_pane, waiting_keys, last = {}, {}, {}, {}
  for _, it in pairs(I.items) do
    by_pane[it.pane_id] = it
  end
  for _, v in ipairs(views) do
    if v.state == 'idle' or v.state == 'done' then
      -- Feature 007: a finished turn (data model, Waiting episode).
      local marker = marker_for(v)
      local key = waiting_key(v, marker)
      present[key], waiting_keys[v.pane_id] = true, key
      last[v.pane_id] = { state = v.state, marker = marker }
      local pl = placement[v.pane_id] or {}
      local rec = I.items[key] or I.hidden[key]
      if not rec then
        local a, why = M.adapter_for(v.kind)
        local prev = by_pane[v.pane_id]
        rec = {
          key = key, type = 'waiting', pane_id = v.pane_id, terminal_id = v.terminal_id, kind = v.kind,
          session = v.session, completion = marker, from_herdr = v.completion ~= nil, seq = v.seq or 0,
          first_seen = now, skipped = false, adapter = a, adapter_reason = why, reads = 0,
          notice = prev and prev.notice or nil,
        }
        I.hidden[key] = rec
        place_item(rec, v, pl)
        read_waiting_rec(rec)
      end
      local had = rec.project
      place_item(rec, v, pl)
      rec.state, rec.seq = v.state, v.seq or 0
      -- Feature 019 (spec edge case: late placement): a finished turn first
      -- seen outside every project, now placed in one whose judge runs
      -- elsewhere, is followed.
      if had == nil and rec.project ~= nil and I.hidden[rec.key] == rec and not rec.reading
        and (rec.reads or 0) >= 1 and not I.follows[rec.pane_id] then
        late_follow(rec)
      end
    elseif v.state ~= 'ended' then
      last[v.pane_id] = { state = v.state }
    end
    if v.state == 'blocked' then
      local key = episode_key(v)
      present[key] = true
      local it = I.items[key]
      if not it then
        local a, why = M.adapter_for(v.kind)
        local prev = by_pane[v.pane_id]
        it = {
          key = key, pane_id = v.pane_id, terminal_id = v.terminal_id, kind = v.kind, session = v.session,
          seq = v.seq or 0, first_seen = now, skipped = false, adapter = a, adapter_reason = why,
          notice = prev and prev.notice or nil,
        }
        I.items[key] = it
        read_item(it)
      end
      local pl = placement[v.pane_id] or {}
      it.project, it.feature = pl.project, pl.feature or 'feature unknown'
      it.agent_name, it.blocked_label = v.name, v.blocked_label
    end
  end
  for key in pairs(I.items) do
    if not present[key] then
      I.items[key] = nil
    end
  end
  for key in pairs(I.hidden) do
    if not present[key] then
      I.hidden[key] = nil
    end
  end
  I.last_state = last
  -- Feature 019: a follow ends with its turn (works, blocks, ends, or a
  -- new completion); its item went with the turn above.
  for _, f in pairs(vim.deepcopy(vim.tbl_keys(I.follows))) do
    local fo = I.follows[f]
    if fo and not present[fo.rec.key] then
      end_follow(fo)
    end
  end
  check_watches(views, waiting_keys)
  ensure_tick()
  changed()
end

--- Whether an item is still listed (late callbacks of the policy).
function M.alive(it)
  return it ~= nil and I.items[it.key] == it
end

--- Redraw the views after a change made outside this module (the policy).
function M.changed()
  changed()
end

--- Not-skipped items first, then skipped; oldest first, then pane ID.
function M.items()
  local list = {}
  for _, it in pairs(I.items) do
    list[#list + 1] = it
  end
  table.sort(list, function(a, b)
    if a.skipped ~= b.skipped then
      return not a.skipped
    end
    if a.first_seen ~= b.first_seen then
      return a.first_seen < b.first_seen
    end
    return a.pane_id < b.pane_id
  end)
  return list
end

function M.item_for(pane_id)
  for _, it in pairs(I.items) do
    if it.pane_id == pane_id then
      return it
    end
  end
end

function M.age(it)
  local s = math.floor((uv.now() - it.first_seen) / 1000)
  if s < 60 then
    return s .. 's'
  elseif s < 3600 then
    return math.floor(s / 60) .. 'm'
  end
  return math.floor(s / 3600) .. 'h'
end

--- The adapter's name as shown, with why it fell back to generic.
function M.adapter_label(it)
  local why = it.adapter_failed or it.adapter_reason
  if why then
    return 'generic (' .. why .. ')'
  end
  return agents.sanitize(it.adapter.name)
end

--- The question as shown on one line, or why there is none.
--- Second value: true when the text is the agent's, false for SpecForge's
--- own placeholders, which never take the question style (Review 1 S2).
function M.question_start(it)
  if it.type == 'waiting' then
    local q = it.wparse and it.wparse.question or ''
    if q == '' then
      return '(question not read)', false
    end
    return vim.split(q, '\n', { plain = true })[1] or '', true
  end
  if not it.parse then
    return '(reading…)', false
  end
  if it.parse.understood then
    -- Every question line, joined, so a permission prompt shows its
    -- command and not only "Do you want to proceed?" (dogfooding F2).
    return table.concat((M.display(it.parse)), ' · '), true
  end
  if it.blocked_label then
    return it.blocked_label, true
  end
  return '(question could not be read)', false
end

--- Whether an answer is being checked or sent (005 actions wait for it).
function M.sending()
  return I.sending and true or false
end

--- How prompts name an item's agent: the feature, which tells apart
--- several agents of one kind (dogfooding F4), otherwise the kind.
function M.who(it)
  if it.feature and it.feature ~= 'feature unknown' then
    return agents.sanitize(it.feature)
  end
  return it.agent_name or 'agent'
end

--- The marker of an item: ~ skipped, ? waiting for a reply, ! blocked.
function M.mark(it)
  return it.skipped and '~' or (it.type == 'waiting' and '?' or '!')
end

--- The judge's suffix for a waiting item (" → would reply S1", …), or ''.
local function policy_suffix(it)
  if it.type ~= 'waiting' or it.decision == nil then
    return ''
  end
  local ok, policy = pcall(require, 'specforge.policy')
  return ok and policy.suffix(it) or ''
end

--- The dashboard's line for an item (contracts/dashboard.md), and the
--- 0-based byte range of the question excerpt in it (008, nil when empty).
function M.line_for(it)
  local head = string.format('%s %s · %s · %s · ', M.mark(it), it.agent_name or 'agent',
    agents.sanitize(it.feature), M.age(it))
  local q, from_agent = M.question_start(it)
  local text = head .. q .. policy_suffix(it)
  if q == '' or not from_agent then
    return text
  end
  return text, #head, #head + #q
end

--- The style of an item's marker (008): ! blocked, ? waiting, ~ none.
function M.mark_group(it)
  local m = M.mark(it)
  if m == '!' then
    return ui.state_group('blocked')
  elseif m == '?' then
    return ui.state_group('waiting')
  end
end

---------------------------------------------------------------------------
-- Notices
---------------------------------------------------------------------------

--- Show a notice on the item and through vim.notify; quiet: only on the
--- item (the policy notifies by its own setting, Feature 007).
local function notice(it, text, level, quiet)
  if it then
    it.notice = text
  end
  if not quiet then
    vim.notify('SpecForge: ' .. text, level or vim.log.levels.INFO)
  end
  changed()
end

---------------------------------------------------------------------------
-- The delivery watch (T016, R8)
---------------------------------------------------------------------------

finish_watch = function(w, typ)
  if I.watches[w.pane_id] ~= w then
    return
  end
  I.watches[w.pane_id] = nil
  if w.timer and not w.timer:is_closing() then
    w.timer:stop()
    w.timer:close()
  end
  local ok, err = audit.append(w.project, { id = w.entry_id, type = typ })
  if typ == 'not_confirmed' then
    notice(M.item_for(w.pane_id), w.agent_name .. ' may not have taken the ' .. (w.waiting and 'reply' or 'answer')
      .. ' · ' .. ui.hint_text({ { 'f', 'pane' } }), vim.log.levels.WARN)
  end
  if not ok then
    notice(nil, 'Could not write the audit trail (' .. tostring(err) .. ').', vim.log.levels.ERROR)
  end
  changed()
end

local function start_watch(it, entry_id)
  local w = { entry_id = entry_id, key = it.key, project = it.project, pane_id = it.pane_id,
    agent_name = it.agent_name, waiting = it.type == 'waiting' }
  w.timer = uv.new_timer()
  local gen = I.gen
  w.timer:start(M.config().confirm_ms, 0, function()
    vim.schedule(function()
      if I.gen == gen then
        finish_watch(w, 'not_confirmed')
      end
    end)
  end)
  local old = I.watches[it.pane_id]
  if old and old.timer and not old.timer:is_closing() then
    old.timer:stop()
    old.timer:close()
  end
  I.watches[it.pane_id] = w
end

---------------------------------------------------------------------------
-- Answering (T015)
---------------------------------------------------------------------------

local REFUSAL_TEXT = {
  not_blocked = function(it)
    return 'Not sent: ' .. it.agent_name .. ' is no longer waiting.'
  end,
  not_waiting = function(it) -- Feature 007
    return 'Not sent: ' .. it.agent_name .. ' is no longer waiting.'
  end,
  worked_since = function(it) -- Feature 007
    return 'Not sent: ' .. it.agent_name .. ' worked since you opened this.'
  end,
  ended = function(it)
    return 'Not sent: ' .. it.agent_name .. ' has ended.'
  end,
  replaced = function(it)
    return 'Not sent: ' .. it.agent_name .. ' was replaced.'
  end,
  question_changed = function()
    return 'Not sent: the question changed.'
  end,
  input_not_empty = function(it) -- Feature 018 D1
    return "Not sent: there is unsent text in " .. it.agent_name .. "'s input box."
  end,
  rule_being_saved = function(it) -- 018 Review 2 N1 (the judge's reply only)
    return 'Not sent: a rule is being saved for ' .. it.agent_name .. "'s question."
  end,
  herdr_unavailable = function()
    return 'Not sent: Herdr is not available.'
  end,
  unsafe_input = function()
    return 'Not sent: adapter produced unsafe input.'
  end,
  adapter_error = function(it)
    return 'Not sent: adapter ' .. agents.sanitize(it.adapter.name) .. ' failed.'
  end,
}

local SEND_ERRORS = {
  pane_not_found = "the agent's pane is gone",
  invalid_key = 'the adapter asked for a key Herdr does not know',
  transport = 'Herdr did not answer; the outcome is unknown',
  unknown_reply = "Herdr's reply was not understood; the outcome is unknown",
}

--- Cut from the left so that the end (the answer) stays visible.
local function cut_left(s, n)
  if vim.fn.strchars(s) <= n then
    return s
  end
  return '…' .. vim.fn.strcharpart(s, vim.fn.strchars(s) - (n - 1))
end

--- Fresh checks just before a send (R3), against the episode and the
--- question fingerprint the developer saw. cb(reason | nil, fresh_parse).
local function fresh_checks(it, seen_fp, cb)
  herdr.fresh_snapshot(function(snap)
    if not snap then
      return cb('herdr_unavailable')
    end
    local p, a
    for _, x in ipairs(snap.panes or {}) do
      if x.pane_id == it.pane_id then
        p = x
      end
    end
    for _, x in ipairs(snap.agents or {}) do
      if type(x) == 'table' and x.pane_id == it.pane_id then
        a = x
      end
    end
    if not p or (not a and not (type(p.agent) == 'string' and p.agent ~= '')) then
      return cb('ended')
    end
    local tid = type(p.terminal_id) == 'string' and p.terminal_id or nil
    local session = type(p.agent_session) == 'table' and type(p.agent_session.value) == 'string'
      and p.agent_session.value or nil
    if tid ~= it.terminal_id or agents.sanitize(p.agent) ~= it.kind or session ~= it.session then
      return cb('replaced')
    end
    local seq = a and type(a.state_change_seq) == 'number' and a.state_change_seq or 0
    if p.agent_status ~= 'blocked' or seq ~= it.seq then
      return cb('not_blocked')
    end
    herdr.read_pane(it.pane_id, 'visible', nil, function(err, text)
      if err then
        return cb('herdr_unavailable')
      end
      local parse = M.safe_read(it.adapter, split_screen(text))
      if M.fingerprint(parse) ~= seen_fp then
        return cb('question_changed', parse, text)
      end
      cb(nil, parse)
    end)
  end)
end

--- The fields shared by `authorized` and `refused` records.
local function base_record(it, parse, ans, id)
  local question, choices, shortened = audit.fit(parse.question, parse.choices)
  local answer = { kind = ans.kind, value = audit.mask(audit.clean(ans.value)) }
  if ans.kind == 'choice' then
    answer.id = ans.id
  end
  return {
    id = id, project = it.project or vim.NIL, feature = it.feature,
    agent = { name = it.agent_name, kind = it.kind, pane_id = it.pane_id, terminal_id = it.terminal_id or vim.NIL,
      session = it.session or vim.NIL, seq = it.seq },
    question = question, choices = choices, shortened = shortened, answer = answer,
    authorized_by = 'developer', via = 'inbox', adapter = agents.sanitize(it.adapter.name),
  }
end

local function refuse(it, rec, reason, done, quiet)
  rec.type, rec.reason = 'refused', reason
  local ok, err = audit.append(it.project, rec)
  notice(it, REFUSAL_TEXT[reason](it), vim.log.levels.WARN, quiet)
  if not ok then
    notice(nil, 'Could not write the audit trail (' .. tostring(err) .. ').', vim.log.levels.ERROR)
  end
  herdr.resync()
  done('refused:' .. reason)
end

--- Send validated steps to one pane in order, stopping at the first error.
--- finish(err | nil, steps_sent). Never retried.
local function run_steps(pane_id, steps, token, finish)
  local sent = 0
  local function step(i)
    if i > #steps then
      return finish(nil, sent)
    end
    local s = steps[i]
    local params = { pane_id = pane_id, text = s.text }
    if s.keys and #s.keys > 0 then
      params.keys = s.keys
    end
    local called, cerr = pcall(herdr.act, 'pane.send_input', params, token, function(err)
      if err then
        if err.code == 'invalid' then
          -- A reply of the wrong shape: the input may have arrived
          -- (Review 1 N6).
          err = { code = 'unknown_reply', message = err.message }
        end
        return finish(err, sent)
      end
      sent = sent + 1
      step(i + 1)
    end)
    if not called then
      finish({ code = 'invalid', message = tostring(cerr) }, sent)
    end
  end
  step(1)
end

--- Answer an item: ans = {kind = 'choice', id} or {kind = 'text', text}.
--- on_done(outcome) is for tests: 'sent', 'send_failed', 'refused:<reason>',
--- 'cancelled', 'not_written' or the reason nothing was asked.
function M.answer(it, ans, on_done)
  local function done(outcome)
    if on_done then
      on_done(outcome)
    end
  end
  if I.sending then
    notice(it, 'Another answer is being sent; wait for it.')
    return done('busy')
  end
  local w = I.watches[it.pane_id]
  if w and w.key == it.key then
    notice(it, 'An answer was just sent. Waiting for ' .. it.agent_name .. '…')
    return done('watching')
  end
  -- What the developer saw: a re-read while the confirmation is open
  -- must not change what is checked (R3).
  local parse, seen_fp = it.parse, it.fingerprint
  if not parse or not parse.understood then
    notice(it, UNREAD)
    return done('not_understood')
  end
  local value
  if ans.kind == 'choice' then
    for _, c in ipairs(parse.choices) do
      if c.id == ans.id then
        value = c.label
      end
    end
    if not value then
      return done('no_choice')
    end
  else
    if not parse.free_text then
      notice(it, 'Not sent: this agent takes no free text here.')
      return done('no_free_text')
    end
    if type(ans.text) ~= 'string' or ans.text == '' then
      return done('empty')
    end
    if ans.text:find('[\n\r]') then
      notice(it, 'Not sent: this agent takes one line.')
      return done('multiline')
    end
    value = ans.text
  end
  local a = { kind = ans.kind, id = ans.id, text = ans.text, value = value }
  local shown = ans.kind == 'choice' and (ans.id .. ' ' .. agents.sanitize(value)) or agents.sanitize(value)
  local prompt = cut_left(string.format('Send to %s: %s?', M.who(it), shown), M.PROMPT_MAX)
  local gen = I.gen
  vim.ui.select({ 'Send', 'Cancel' }, { prompt = prompt }, function(choice)
    if I.gen ~= gen then
      return done('closed')
    end
    if choice ~= 'Send' then
      return done('cancelled') -- nothing sent, nothing recorded
    end
    if I.sending then
      notice(it, 'Another answer is being sent; wait for it.')
      return done('busy')
    end
    if herdr.action_running() then
      notice(it, 'Not sent: a feature action is running; answer when it reports back.')
      return done('busy')
    end
    I.sending = true
    local function release(outcome)
      I.sending = false
      changed()
      sends_ended()
      done(outcome)
    end
    fresh_checks(it, seen_fp, function(reason, fresh, text)
      if I.gen ~= gen then
        I.sending = false
        return done('closed')
      end
      local id = audit.new_id()
      local rec = base_record(it, reason and parse or fresh, a, id)
      if reason then
        if reason == 'question_changed' and text and I.items[it.key] == it then
          apply_screen(it, text) -- show the new question
        end
        return refuse(it, rec, reason, release)
      end
      local ok, steps, why = pcall(it.adapter.deliver, fresh, { kind = a.kind, id = a.id, text = a.text })
      if not ok then
        return refuse(it, rec, 'adapter_error', release)
      end
      if steps == nil and why ~= nil then
        return refuse(it, rec, 'adapter_error', release)
      end
      if not M.check_steps(steps) then
        return refuse(it, rec, 'unsafe_input', release)
      end
      -- Checked before the authorized record, so a record is never left
      -- without its send (Review 1 B1). Nothing runs in between.
      if herdr.action_running() then
        notice(it, 'Not sent: a feature action is running; answer when it reports back.')
        return release('busy')
      end
      rec.type = 'authorized'
      local wrote, werr = audit.append(it.project, rec)
      if not wrote then
        notice(it, 'Not sent: could not write the audit trail (' .. tostring(werr) .. ').', vim.log.levels.ERROR)
        return release('not_written')
      end
      local token = herdr.begin_action('inbox.answer')
      local function finish(err, sent)
        herdr.end_action(token)
        local out
        if err then
          out = { id = id, type = 'send_failed', steps_sent = sent, error = err.code }
        else
          out = { id = id, type = 'sent', steps_sent = sent }
        end
        local ok2, oerr = audit.append(it.project, out)
        if err then
          notice(it, 'Send failed: ' .. (SEND_ERRORS[err.code] or agents.sanitize(err.code)) .. '.',
            vim.log.levels.ERROR)
        else
          start_watch(it, id)
          notice(it, 'Sent. Waiting for ' .. it.agent_name .. '…')
        end
        if not ok2 then
          notice(nil, 'Could not write the audit trail (' .. tostring(oerr) .. ').', vim.log.levels.ERROR)
        end
        herdr.resync()
        release(err and 'send_failed' or 'sent')
      end
      run_steps(it.pane_id, steps, token, finish)
    end)
  end)
end

---------------------------------------------------------------------------
-- Replying to a waiting agent (Feature 007, T018–T020)
---------------------------------------------------------------------------

--- Feature 007 amendment (research R14): whether `question` is on the
--- screen `lines`. Both are cleaned of escapes and box drawing characters,
--- then every whitespace is removed, so soft wraps that split words,
--- indentation and re-wrapping after a resize do not matter. Secrets are
--- masked on both sides first, since the judge only sees a masked screen.
--- A question cut to 500 characters ("…") is compared without its cut mark.
local BOX = { '│', '┃', '╭', '╮', '╰', '╯', '─', '━' }

local function squash(s)
  s = audit.mask(audit.clean(s))
  for _, ch in ipairs(BOX) do
    s = s:gsub(ch, '')
  end
  return (s:gsub('%s', ''))
end

--- Review 1 L2: the judge's question must have some substance, so that a
--- single letter that happens to be on the screen does not count as found.
M.MIN_JUDGE_QUESTION = 3

function M.judge_question_ok(question)
  return type(question) == 'string' and vim.fn.strchars((squash(question):gsub('…$', ''))) >= M.MIN_JUDGE_QUESTION
end

function M.on_screen(question, lines)
  if type(question) ~= 'string' or type(lines) ~= 'table' then
    return false
  end
  local parts = {}
  for i, l in ipairs(lines) do
    parts[i] = agents.sanitize(squash(l), math.huge)
  end
  local q = squash(question):gsub('…$', '')
  q = agents.sanitize(q, math.huge):gsub('%s', '')
  return q ~= '' and table.concat(parts):find(q, 1, true) ~= nil
end

--- Fresh checks just before a reply (R2, amended by R14): the same agent,
--- still idle or done, the same finished turn, and the question the
--- developer saw (`seen`) still on the screen. Text added below it (a
--- recap) does not refuse. Since 018 (D1), unsent text in the input box,
--- as the adapter reads it, refuses. cb(reason | nil, wparse).
local function waiting_checks(it, seen, cb)
  herdr.fresh_snapshot(function(snap)
    if not snap then
      return cb('herdr_unavailable')
    end
    local p, a
    for _, x in ipairs(snap.panes or {}) do
      if x.pane_id == it.pane_id then
        p = x
      end
    end
    for _, x in ipairs(snap.agents or {}) do
      if type(x) == 'table' and x.pane_id == it.pane_id then
        a = x
      end
    end
    if not p or (not a and not (type(p.agent) == 'string' and p.agent ~= '')) then
      return cb('ended')
    end
    local tid = type(p.terminal_id) == 'string' and p.terminal_id or nil
    local session = type(p.agent_session) == 'table' and type(p.agent_session.value) == 'string'
      and p.agent_session.value or nil
    if tid ~= it.terminal_id or agents.sanitize(p.agent) ~= it.kind or session ~= it.session then
      return cb('replaced')
    end
    if p.agent_status ~= 'idle' and p.agent_status ~= 'done' then
      return cb('not_waiting')
    end
    local completion = a and type(a.completion_seq) == 'number' and a.completion_seq or nil
    if completion then
      if completion ~= it.completion then
        return cb('worked_since')
      end
    else
      -- Without completion_seq a state change since the item was listed
      -- may be new work: refuse rather than guess (R2).
      local seq = a and type(a.state_change_seq) == 'number' and a.state_change_seq or 0
      if it.from_herdr or seq ~= it.seq then
        return cb('worked_since')
      end
    end
    herdr.read_pane(it.pane_id, 'visible', nil, function(err, text)
      if err then
        return cb('herdr_unavailable')
      end
      local lines = split_screen(text)
      if not M.on_screen(seen and seen.question, lines) then
        local wp = M.safe_read_waiting(it.adapter, lines)
        return cb('question_changed', wp)
      end
      -- Feature 018 dogfooding D1: never type onto text left in the agent's
      -- input box (the reply would be glued to it). Read by the adapter;
      -- 'unknown' never refuses.
      local okp, policy = pcall(require, 'specforge.policy')
      if not okp then
        return cb(nil, seen)
      end
      policy.read_input_box(it, lines, function(box)
        if box == 'text' then
          return cb('input_not_empty')
        end
        cb(nil, seen)
      end)
    end)
  end)
end

--- The fields every audit record of a waiting item carries (data model,
--- Audit records): the 006 base fields, item = 'waiting' and the marker.
function M.waiting_base(it, wparse)
  local question, choices, shortened = audit.fit((wparse or it.wparse or {}).question or '', {})
  return {
    project = it.project or vim.NIL, feature = it.feature, item = 'waiting',
    agent = { name = it.agent_name, kind = it.kind, pane_id = it.pane_id, terminal_id = it.terminal_id or vim.NIL,
      session = it.session or vim.NIL, seq = it.seq, completion = it.completion },
    question = question, choices = choices, shortened = shortened, adapter = agents.sanitize(it.adapter.name),
  }
end

--- Send one line to a waiting item: the shared path of a developer reply
--- and an automatic one. auth = {by = 'developer'|'judge', via =
--- 'inbox'|'judge', action = 'inbox.reply'|'judge.reply', proposal?,
--- judge?}. done(outcome): 'sent', 'send_failed', 'refused:<reason>',
--- 'action_busy', 'busy', 'watching', 'not_written', 'multiline', 'empty'
--- or 'closed'. Nothing is ever retried.
local function send_reply(it, text, auth, done)
  done = done or function() end
  local quiet = auth.by ~= 'developer'
  if type(text) ~= 'string' or text == '' then
    return done('empty')
  end
  if text:find('[\n\r]') then
    notice(it, 'Not sent: this agent takes one line.', nil, quiet)
    return done('multiline')
  end
  if I.sending then
    notice(it, 'Another answer is being sent; wait for it.', nil, quiet)
    return done('busy')
  end
  local w = I.watches[it.pane_id]
  if w and w.key == it.key then
    notice(it, 'A reply was just sent. Waiting for ' .. it.agent_name .. '…', nil, quiet)
    return done('watching')
  end
  -- What the developer (or the judge) saw.
  local wparse = it.wparse
  I.sending, it.sending = true, true
  local gen = I.gen
  local function release(outcome)
    I.sending, it.sending = false, nil
    changed()
    sends_ended()
    done(outcome)
  end
  waiting_checks(it, wparse, function(reason, fresh)
    if I.gen ~= gen then
      I.sending, it.sending = false, nil
      return done('closed')
    end
    local rec = M.waiting_base(it, wparse)
    rec.id = audit.new_id()
    rec.answer = { kind = 'text', value = audit.mask(audit.clean(text)) }
    rec.authorized_by, rec.via = auth.by, auth.via
    rec.proposal, rec.judge = auth.proposal, auth.judge
    rec.rule = auth.rule -- Feature 018 (FR-007): "Send now" after saving this rule
    if reason then
      if reason == 'question_changed' and fresh and fresh.waiting and I.items[it.key] == it then
        it.wparse, it.fingerprint = fresh, M.waiting_fingerprint(fresh) -- show the new question
      end
      return refuse(it, rec, reason, release, quiet)
    end
    local steps, why = M.reply_steps(it.adapter, fresh, text)
    if not steps then
      return refuse(it, rec, why, release, quiet)
    end
    -- 018 Review 2 N1: `m` pressed while the judge's reply was being
    -- checked: the judge does not type it.
    if auth.by == 'judge' and require('specforge.policy').held(it) then
      return refuse(it, rec, 'rule_being_saved', release, quiet)
    end
    local token = herdr.begin_action(auth.action)
    if not token then
      notice(it, 'Not sent: another action is running.', vim.log.levels.WARN, quiet)
      return release('action_busy')
    end
    rec.type = 'authorized'
    local wrote, werr = audit.append(it.project, rec)
    if not wrote then
      herdr.end_action(token)
      notice(it, 'Not sent: could not write the audit trail (' .. tostring(werr) .. ').', vim.log.levels.ERROR)
      return release('not_written')
    end
    if auth.by == 'developer' then
      it.developer_replied = true -- the judge never replies in this turn (Review 1 S1)
    end
    run_steps(it.pane_id, steps, token, function(err, sent)
      herdr.end_action(token)
      local out = err and { id = rec.id, type = 'send_failed', steps_sent = sent, error = err.code }
        or { id = rec.id, type = 'sent', steps_sent = sent }
      local ok2, oerr = audit.append(it.project, out)
      if err then
        notice(it, 'Send failed: ' .. (SEND_ERRORS[err.code] or agents.sanitize(err.code)) .. '.', vim.log.levels.ERROR)
      else
        start_watch(it, rec.id)
        if quiet then
          notice(it, 'Judge replied to ' .. it.agent_name .. ': ' .. agents.sanitize(text), nil, true)
        else
          notice(it, 'Sent. Waiting for ' .. it.agent_name .. '…')
        end
      end
      if not ok2 then
        notice(nil, 'Could not write the audit trail (' .. tostring(oerr) .. ').', vim.log.levels.ERROR)
      end
      herdr.resync()
      release(err and 'send_failed' or 'sent')
    end)
  end)
end
M._send_reply = send_reply -- for specforge.policy only

--- The rules list of an item: its main checkout, or its checkout.
local function rules_main(it)
  return it.main or it.project
end

--- After a developer reply was sent on an item the judge left to them
--- (judge on): offer once to save it as a rule (contracts/rules.md).
-- The offer follows only when no rule was named or the judge could not
-- decide; never when a named rule was stopped by a check (Review 1 L3, Review 2 L-b).
local NO_RULE = { no_rule = true, rule_unknown = true, question_not_found = true,
  judge_error = true, judge_timeout = true, judge_invalid = true }

local function offer_learning(it, text)
  local d = type(it.decision) == 'table' and it.decision or nil
  if not d or d.outcome ~= 'asked' or it.learn_offered or not NO_RULE[d.reason_code] then
    return
  end
  local ok, policy = pcall(require, 'specforge.policy')
  if not ok or policy.mode_for(it.project, it.main) == 'off' then
    return
  end
  it.learn_offered = true
  it.learn = { question = it.wparse and it.wparse.question or '', reply = text, kind = d.kind }
  vim.ui.select({ 'Not now', 'Save as a rule…' }, { prompt = 'Answer questions like this automatically next time?' },
    function(choice)
      local t = it.learn
      it.learn = nil
      if choice == 'Save as a rule…' and t then
        require('specforge.rules').learn(rules_main(it), t)
      end
    end)
end

--- The developer's reply to a waiting item, after one confirmation.
--- opts.proposal: the id of the show-only decision being accepted.
--- on_done(outcome) is for tests, as for M.answer.
function M.reply(it, text, opts, on_done)
  opts = opts or {}
  local function done(outcome)
    if on_done then
      on_done(outcome)
    end
  end
  if not it or it.type ~= 'waiting' then
    return done('not_waiting')
  end
  if type(text) ~= 'string' or text == '' then
    return done('empty')
  end
  if text:find('[\n\r]') then
    notice(it, 'Not sent: this agent takes one line.')
    return done('multiline')
  end
  if I.sending then
    notice(it, 'Another answer is being sent; wait for it.')
    return done('busy')
  end
  local w = I.watches[it.pane_id]
  if w and w.key == it.key then
    notice(it, 'A reply was just sent. Waiting for ' .. it.agent_name .. '…')
    return done('watching')
  end
  local prompt = cut_left(string.format('Send to %s (%s): %s?', it.agent_name, agents.sanitize(it.feature),
    agents.sanitize(text)), M.PROMPT_MAX)
  local gen = I.gen
  vim.ui.select({ 'Send', 'Cancel' }, { prompt = prompt }, function(choice)
    if I.gen ~= gen then
      return done('closed')
    end
    if choice ~= 'Send' then
      return done('cancelled') -- nothing sent, nothing recorded
    end
    send_reply(it, text, { by = 'developer', via = 'inbox', proposal = opts.proposal, action = 'inbox.reply' },
      function(outcome)
        done(outcome)
        if outcome == 'sent' and not opts.proposal then
          offer_learning(it, text)
        end
      end)
  end)
end

---------------------------------------------------------------------------
-- The inbox view (T013, T017, T019)
---------------------------------------------------------------------------

local V = { buf = nil, sel = nil, context = nil, anchor = nil }
M._view = V

--- Set by the dashboard: returns live (boolean), Herdr's status line and
--- whether Herdr-app agents are shown (Feature 012).
M.herdr_state = function()
  local st = herdr.status()
  return st == 'live', 'Herdr: ' .. (st or 'not observed'), false
end

--- Why answering is off while the TUI is not live (Feature 012, US3
--- scenario 4): the app's agents are shown read-only.
local function offline_reason()
  local _, _, app = M.herdr_state()
  if app then
    return 'answering needs the Herdr TUI; agents in the Herdr app are shown read-only'
  end
  return 'Herdr is not available'
end

local function view_open()
  return V.buf ~= nil and vim.api.nvim_buf_is_valid(V.buf)
end

--- Agent output for display: no control characters or escapes, tabs as
--- spaces, indentation kept, cut to 200 characters.
local function context_line(s)
  s = s:gsub('\27%[[0-?]*[ -/]*[@-~]', ''):gsub('\27%][^\7\27]*\7', ''):gsub('\27%][^\7\27]*\27\\', '')
    :gsub('\27.?', ''):gsub('\194[\128-\159]', ''):gsub('\t', '    '):gsub('[%z\1-\31\127]', '')
  s = s:gsub('%s+$', '')
  if vim.fn.strchars(s) > M.CONTEXT_WIDTH then
    s = vim.fn.strcharpart(s, 0, M.CONTEXT_WIDTH - 1) .. '…'
  end
  return s
end

--- The selected item, keeping the selection on its pane.
function M.selected()
  local list = M.items()
  for _, it in ipairs(list) do
    if it.pane_id == V.sel then
      return it, list
    end
  end
  V.sel = list[1] and list[1].pane_id or nil
  return list[1], list
end

--- The context lines from a visible screen: the lines just above the
--- question when the adapter understood it, otherwise the last lines, so
--- an unread menu can still be seen. Herdr's 'recent' source showed older
--- scrollback, not what sits above the question (dogfooding F7).
function M.context_from(screen, parse, n, turn, earlier)
  local lines = split_screen(screen)
  while #lines > 0 and vim.trim(lines[#lines]) == '' do
    table.remove(lines)
  end
  local stop = #lines
  local first = parse and parse.understood and vim.split(parse.question or '', '\n', { plain = true })[1]
  -- Feature 019 (R5): with the agent's message known, the output stops
  -- above it (the band shows it), or above the band's first line when the
  -- message is longer than the band (its earlier lines stay here).
  local head = type(turn) == 'table' and turn[1] and vim.trim(turn[1]) or ''
  if head ~= '' then
    for i = #lines, 1, -1 do
      if lines[i]:find(head, 1, true) then
        return M.context_from(table.concat(vim.list_slice(lines, 1, i - 1 + (earlier or 0)), '\n'), nil, n)
      end
    end
  end
  if first and first ~= '' then
    for i = #lines, 1, -1 do
      if lines[i]:find(first, 1, true) then
        stop = i - 1
        break
      end
    end
  end
  local out = {}
  for i = math.max(1, stop - n + 1), stop do
    out[#out + 1] = context_line(lines[i])
  end
  while #out > 0 and out[1] == '' do
    table.remove(out, 1)
  end
  return out
end

--- The parse the context is cut above: a waiting item's question counts
--- as understood (Feature 007).
local function shown_parse(it)
  if it.type == 'waiting' then
    return it.wparse and { understood = true, question = it.wparse.question } or nil
  end
  return it.parse
end

--- Feature 019 (research R5): the lines the question band shows, and how
--- many earlier lines of the message it leaves to the agent output.
local function band_lines(it)
  local wp = it.wparse or {}
  local src
  if type(wp.turn) == 'table' and #wp.turn > 0 then
    src = wp.turn
  elseif wp.question and wp.question ~= '' then
    src = vim.split(wp.question, '\n', { plain = true })
  else
    return {}, 0
  end
  local max = M.config().question_lines
  if #src > max then
    return vim.list_slice(src, #src - max + 1), #src - max
  end
  return src, 0
end
M._band_lines = band_lines

local function read_context(it)
  local pane_id = it.pane_id
  V.context = { pane_id = pane_id, fp = it.fingerprint, lines = nil }
  local gen = I.gen
  herdr.read_pane(pane_id, 'visible', nil, function(err, text)
    if I.gen ~= gen or not V.context or V.context.pane_id ~= pane_id then
      return
    end
    if err then
      V.context.error = agents.sanitize(err)
    else
      local _, earlier = M._band_lines(it)
      V.context.lines = M.context_from(text, shown_parse(it), M.config().context_lines,
        it.type == 'waiting' and it.wparse and it.wparse.turn or nil, earlier)
    end
    M._render_view()
  end)
end


--- Set by the dashboard (Feature 019, T034): where the judge of a main
--- checkout runs, as "in the <label> tab" or "in another SpecForge".
M.judge_where = function()
  return 'in another SpecForge'
end

function M._render_view()
  if not view_open() then
    return
  end
  local it, list = M.selected()
  -- Read again when the item or its question changes, so the context sits
  -- above the question now on screen.
  local sp = it and shown_parse(it)
  if sp and sp.understood
    and (not V.context or V.context.pane_id ~= it.pane_id or V.context.fp ~= it.fingerprint) then
    read_context(it)
  end
  local live, status = M.herdr_state()
  local win = vim.fn.bufwinid(V.buf)
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  local lines = {}
  local marks = {}
  local whole = {} -- Feature 019: lines never cut (questions, judge, separators)
  local sel_line
  local function add(s)
    lines[#lines + 1] = s
  end
  -- Feature 008: style the line just added. Marks come only from this
  -- layout, never from what the text contains (FR-010).
  local function tag(group, is_whole, col_start, col_end)
    if not group then
      return
    end
    if is_whole then
      marks[#marks + 1] = { line = #lines - 1, whole_line = true, group = group }
    else
      marks[#marks + 1] = { line = #lines - 1, col_start = col_start or 0, col_end = col_end or #lines[#lines],
        group = group }
    end
  end
  local function section(title)
    local at = ui.section(lines, marks, title, width)
    whole[at] = true
  end
  -- Lines with marks from a helper (relative line 0 = the first added).
  local function add_all(ls, ms)
    local base = #lines
    vim.list_extend(lines, ls)
    ui.shift(ms, base, marks)
  end
  -- A band line (Feature 019, FR-003–FR-005): wrapped, never cut, with the
  -- inline bar ▌ (one cell, so the text wraps one cell narrower).
  local function add_band(l)
    for _, w in ipairs(ui.wrap(l, math.max(width - 1, 10), '  ', '    ')) do
      add(w)
      whole[#lines] = true
      marks[#marks + 1] = { line = #lines - 1, band = true, bar = '▌', bar_group = ui.QUESTION_BAR }
    end
  end
  -- Review 1 L4: SpecForge's own status line, wrapped and never cut.
  local function add_wrapped(l, first, hang)
    for _, w in ipairs(ui.wrap(l, width, first or '', hang or ((first or '') .. '  '))) do
      add(w)
      whole[#lines] = true
    end
  end
  -- Review 1 B4: the key hints that end the line just added.
  local function key_marks()
    for _, m in ipairs(ui.trailing_key_marks(lines[#lines])) do
      tag(m[3], false, m[1], m[2])
    end
  end
  local function key_line(list_)
    if #lines > 0 and lines[#lines] ~= '' then
      add('')
    end
    add_all(ui.keys(list_, width))
  end
  add(string.format('Inbox — %d waiting', live and #list or 0))
  add_all(ui.keys(ui.VIEW_KEYS.Inbox, width))
  if not live then
    add(status)
    add('')
    local _, _, app = M.herdr_state()
    add(app and 'Answering needs the Herdr TUI; agents in the Herdr app are shown read-only. The audit trail (L) stays available.'
      or 'Answering needs Herdr. The audit trail (L) stays available.')
  elseif #list == 0 then
    add('')
    add('No agent is waiting.')
  else
    add('')
    for _, x in ipairs(list) do
      local where = x.project and (vim.fs.basename(x.project) .. ' / ' .. agents.sanitize(x.feature))
        or agents.sanitize(x.feature)
      local l = string.format('%s %s %s · %s · %s', x == it and '>' or ' ', M.mark(x), x.agent_name,
        where, M.age(x))
      if x == it then
        sel_line = #lines + 1
      end
      add(l)
      local mc = #(x == it and '>' or ' ') + 1
      tag(M.mark_group(x), false, mc, mc + #M.mark(x))
    end
    local parse = shown_parse(it)
    local ok, policy = pcall(require, 'specforge.policy')
    local keys
    if it.type == 'waiting' then
      -- Feature 007 (contracts/dashboard.md, Inbox view: a waiting item).
      section('Question')
      local by = it.wparse.source == 'judge' and (agents.sanitize(it.judge_name or '?') .. ' judge')
        or (M.adapter_label(it) .. ' adapter')
      if it.shared then
        by = by .. ' (' .. M.judge_where(it.main or it.project) .. ')'
      end
      add_wrapped('Waiting for a reply · read by: ' .. by)
      local band, earlier = band_lines(it)
      if #band == 0 then
        add('  question not read · ' .. ui.hint_text({ { 'f', 'pane' } }))
        key_marks()
      end
      if earlier > 0 then
        add_wrapped(string.format('… %d earlier line%s of this message %s under Agent output', earlier,
          earlier == 1 and '' or 's', earlier == 1 and 'is' or 'are'), '  ')
      end
      for _, l in ipairs(band) do
        add_band(l)
      end
      -- Feature 019 (FR-017, FR-018): the judge's part, wrapped, never cut,
      -- behind the judge's rule │.
      local block = ok and policy.block(it) or {}
      if #block > 0 then
        section('Judge')
        for _, e in ipairs(block) do
          local head = e.label and (e.label .. ' ') or ''
          local wrapped = ui.wrap(head .. e.text, math.max(width - 1, 10), '  ', '    ')
          local line0 = #lines -- 0-based index of the entry's first line
          for _, w in ipairs(wrapped) do
            add(w)
            whole[#lines] = true
            marks[#marks + 1] = { line = #lines - 1, bar = '│', bar_group = ui.JUDGE }
          end
          if e.label then
            marks[#marks + 1] = { line = line0, col_start = 2, col_end = 2 + #e.label, group = ui.JUDGE_LABEL }
            for _, m in ipairs(e.label_marks or {}) do -- the rule id inside "rule S1 built-in:"
              marks[#marks + 1] = { line = line0, col_start = 7 + m[1], col_end = 7 + m[2], group = m[3], priority = 210 }
            end
          end
          -- Text marks: exact on the first line (wrap keeps its bytes);
          -- on a later line, at the first place that holds the same bytes.
          local full = head .. e.text
          for _, m in ipairs(e.marks or {}) do
            local a, b = #head + m[1], #head + m[2]
            if 2 + b <= #lines[line0 + 1] then
              marks[#marks + 1] = { line = line0, col_start = 2 + a, col_end = 2 + b, group = m[3] }
            else
              local frag = full:sub(a + 1, b)
              for k = 2, #wrapped do
                local at = lines[line0 + k]:find(frag, 1, true)
                if at then
                  marks[#marks + 1] = { line = line0 + k - 1, col_start = at - 1, col_end = at - 1 + #frag,
                    group = m[3] }
                  break
                end
              end
            end
          end
        end
      end
      keys = { { 't', 'reply' } }
      if ok and policy.proposal(it) then
        keys[#keys + 1] = { 'y', 'accept' }
      end
      if ok and (it.decision ~= nil or (it.project == nil and policy.judge_used())) then
        keys[#keys + 1] = { 'm', 'rule' }
      end
      keys[#keys + 1] = { 's', 'skip' }
      keys[#keys + 1] = { 'f', 'pane' }
    else
      section('Blocked')
      add_wrapped('Question (reported by the agent, adapter: ' .. M.adapter_label(it) .. ')') -- D5
      if not parse then
        add('  (reading…)')
        keys = { { 's', 'skip' }, { 'f', 'pane' } }
      elseif parse.understood then
        local q, cs = M.display(parse)
        for _, l in ipairs(q) do
          add_band(l)
        end
        if #cs > 0 then
          add('Choices')
          for i, c in ipairs(cs) do
            add(string.format('  %d  %s', i, c))
            tag(ui.AGENT_TEXT, false, #string.format('  %d  ', i))
          end
        end
        keys = {}
        if #cs > 0 then
          keys[#keys + 1] = { #cs == 1 and '1' or ('1-' .. #cs), 'answer' }
        end
        if parse.free_text then
          keys[#keys + 1] = { 't', 'reply' }
        end
        keys[#keys + 1] = { 's', 'skip' }
        keys[#keys + 1] = { 'f', 'pane' }
      else
        if it.blocked_label then
          add('  ' .. it.blocked_label)
          tag(ui.AGENT_TEXT)
        end
        add('  ' .. UNREAD)
        key_marks()
        keys = { { 's', 'skip' }, { 'f', 'pane' } }
      end
    end
    key_line(keys)
    if it.notice then
      add('Notice: ' .. it.notice)
      key_marks()
    end
    -- Only for a question that was read: for one that was not, a cut of the
    -- screen is noise, and the developer opens the pane (dogfooding F8).
    if parse and parse.understood then
      section('Agent output (not stored)')
      local ctx = V.context
      if ctx and ctx.pane_id == it.pane_id then
        if ctx.error then
          add('  (could not be read: ' .. ctx.error .. ')')
        elseif ctx.lines then
          -- Runs of blank lines are shown as one.
          local blank = false
          for _, l in ipairs(ctx.lines) do
            if l == '' then
              if not blank then
                add('')
              end
              blank = true
            else
              add('  ' .. l)
              tag(ui.AGENT_TEXT)
              blank = false
            end
          end
        else
          add('  (reading…)')
        end
      end
    end
  end
  for i, l in ipairs(lines) do
    if not whole[i] and vim.fn.strdisplaywidth(l) > width then
      lines[i] = vim.fn.strcharpart(l, 0, math.max(1, width - 1)) .. '…'
    end
  end
  -- A redraw keeps where the reader scrolled to; the cursor goes to the
  -- item only when the selection (or the window) changed.
  local key = it and it.pane_id or false
  local keep = win ~= -1 and V.placed and V.placed.key == key and V.placed.win == win
  local view = keep and vim.api.nvim_win_call(win, vim.fn.winsaveview)
  vim.bo[V.buf].modifiable = true
  vim.api.nvim_buf_set_lines(V.buf, 0, -1, false, lines)
  ui.apply(V.buf, marks)
  vim.bo[V.buf].modifiable = false
  vim.bo[V.buf].modified = false
  if view then
    view.lnum = math.min(view.lnum, #lines)
    view.topline = math.min(view.topline, #lines)
    vim.api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
  elseif win ~= -1 and sel_line then
    vim.api.nvim_win_set_cursor(win, { sel_line, 0 })
  end
  V.placed = win ~= -1 and { key = key, win = win } or nil
end

M.on_change('inbox-view', function()
  M._render_view()
end)

function M.move(delta)
  local it, list = M.selected()
  if not it then
    return
  end
  for i, x in ipairs(list) do
    if x == it then
      local nx = list[math.max(1, math.min(#list, i + delta))]
      V.sel = nx.pane_id
    end
  end
  V.placed = nil
  M._render_view()
end

--- 1–9 on the selected item.
function M.answer_choice(n, on_done)
  local it = M.selected()
  if not it then
    return on_done and on_done('none')
  end
  -- The view hides the items while Herdr is not live (Review 1 N3).
  if not M.herdr_state() then
    notice(it, 'Not sent: ' .. offline_reason() .. '.')
    return on_done and on_done('herdr_unavailable')
  end
  if it.type == 'waiting' then
    notice(it, 'this agent is waiting for a reply · ' .. ui.hint_text({ { 't', 'reply' } }))
    return on_done and on_done('waiting')
  end
  local parse = it.parse
  if not parse or not parse.understood then
    notice(it, UNREAD)
    return on_done and on_done('not_understood')
  end
  local c = parse.choices[n]
  if not c then
    return on_done and on_done('no_choice')
  end
  M.answer(it, { kind = 'choice', id = c.id }, on_done)
end

--- t on the selected item: one line of free text.
function M.answer_text(on_done)
  local it = M.selected()
  if not it then
    return on_done and on_done('none')
  end
  -- The view hides the items while Herdr is not live (Review 1 N3).
  if not M.herdr_state() then
    notice(it, 'Not sent: ' .. offline_reason() .. '.')
    return on_done and on_done('herdr_unavailable')
  end
  if it.type == 'waiting' then
    -- Feature 007: one line for a waiting agent.
    return vim.ui.input({ prompt = 'Reply to ' .. it.agent_name .. ': ' }, function(text)
      if text == nil or text == '' then
        return on_done and on_done('cancelled')
      end
      M.reply(it, text, {}, on_done)
    end)
  end
  local parse = it.parse
  if not parse or not parse.understood then
    notice(it, UNREAD)
    return on_done and on_done('not_understood')
  end
  if not parse.free_text then
    notice(it, 'Not sent: this agent takes no free text here.')
    return on_done and on_done('no_free_text')
  end
  vim.ui.input({ prompt = 'Answer for ' .. M.who(it) .. ': ' }, function(text)
    if text == nil or text == '' then
      return on_done and on_done('cancelled')
    end
    M.answer(it, { kind = 'text', text = text }, on_done)
  end)
end

--- y on the selected item: accept the judge's show-only proposal, which
--- fills in the rule's current reply; then the usual confirmation.
function M.accept_selected(on_done)
  local it = M.selected()
  if not it then
    return on_done and on_done('none')
  end
  if not M.herdr_state() then
    notice(it, 'Not sent: ' .. offline_reason() .. '.')
    return on_done and on_done('herdr_unavailable')
  end
  local d = it.type == 'waiting' and require('specforge.policy').proposal(it) or nil
  if not d then
    -- Say why and what to press instead (dogfooding finding D4).
    local text
    if it.type ~= 'waiting' then
      text = 'Nothing to accept · ' .. ui.hint_text({ { '1-9', 'answer' }, { 't', 'reply' } })
    elseif type(it.decision) == 'table' and it.decision.outcome == 'asked' then
      text = 'Nothing to accept: the judge leaves this one to you ('
        .. require('specforge.audit').reason_text(it.decision.reason_code) .. ') · ' .. ui.hint_text({ { 't', 'reply' } })
    else
      text = 'Nothing to accept: the judge proposes no reply here · ' .. ui.hint_text({ { 't', 'reply' } })
    end
    notice(it, text)
    return on_done and on_done('no_proposal')
  end
  M.reply(it, d.reply, { proposal = d.id }, on_done)
end

--- m on the selected waiting item: save a rule for questions like it
--- (Feature 007 amendment, contracts/rules.md#learning). Feature 018: the
--- item is held against re-judging for this turn; with no suggested kind
--- the `ai` judge suggests one first; after a save, "Send '<reply>' to
--- <agent> now?" sends through the developer-reply path (FR-005–FR-008).
--- on_done(outcome) is for tests: nil (nothing saved), the rule (saved,
--- no Send step), 'not_now', or the send's outcome.
function M.learn_selected(on_done)
  local function finish(outcome)
    if on_done then
      on_done(outcome)
    end
  end
  local it = M.selected()
  if not it or it.type ~= 'waiting' then
    if it then
      notice(it, 'Rules are for agents waiting for a reply; answer this one with a number or t.')
    end
    return finish(nil)
  end
  local d = type(it.decision) == 'table' and it.decision or {}
  local rules = require('specforge.rules')
  local policy = require('specforge.policy')
  it.rejudge_hold, it.learning = it.completion, true
  local function start(kind)
    rules.learn(rules_main(it), { question = it.wparse and it.wparse.question or '', kind = kind }, function(rule)
      it.learning = nil
      if rule == nil then
        -- Cancelled: no hold; a rules change missed meanwhile is judged now.
        it.rejudge_hold = nil
        local missed = it.rejudge_missed
        it.rejudge_missed = nil
        if not missed and type(it.decision) == 'table' and it.decision.reason_code == 'rule_being_saved' then
          missed = { cause = 'hold_released' } -- 018 Review 2 L1: judged while held
        end
        if missed then
          M.rejudge(it, missed)
        end
        return finish(nil)
      end
      it.rejudge_missed = nil -- the hold stays for this turn in every case
      local w = I.watches[it.pane_id]
      if not M.alive(it) or it.type ~= 'waiting' or (w and w.key == it.key) or it.sending
        or policy.judge_replied(it) then
        -- Review 1 L1: say why "Send now" is not offered.
        notice(nil, 'Rule ' .. rule.id .. ' saved; ' .. it.agent_name .. ' was answered meanwhile, so nothing to send.')
        return finish(rule)
      end
      local prompt = cut_left("Send '" .. agents.sanitize(rule.reply) .. "' to " .. it.agent_name .. ' now?',
        M.PROMPT_MAX)
      vim.ui.select({ 'Not now', 'Send' }, { prompt = prompt }, function(choice)
        if choice ~= 'Send' then
          return finish('not_now')
        end
        if not M.herdr_state() then
          notice(it, 'Not sent: ' .. offline_reason() .. '.')
          return finish('herdr_unavailable')
        end
        send_reply(it, rule.reply, { by = 'developer', via = 'inbox', action = 'inbox.reply',
          rule = { list = rule.list, id = rule.id } }, finish)
      end)
    end)
  end
  if d.kind or not policy.ai_configured(it) then
    return start(d.kind)
  end
  vim.notify('SpecForge: Kind: suggesting…', vim.log.levels.INFO)
  policy.suggest_kind(it, function(kind)
    if not M.alive(it) or it.type ~= 'waiting' then
      it.learning, it.rejudge_hold, it.rejudge_missed = nil, nil, nil
      notice(nil, 'Item gone; no rule saved.')
      return finish(nil)
    end
    start(kind)
  end)
end

--- s: skip or unskip the selected item. Sends and records nothing.
function M.skip_selected()
  local it = M.selected()
  if it then
    it.skipped = not it.skipped
    changed()
  end
end

--- f: focus the selected item's pane (Feature 004, the dashboard's path).
function M.focus_selected(on_done)
  local it = M.selected()
  if not it then
    return on_done and on_done(false)
  end
  require('specforge.dashboard').focus_pane(it.pane_id, on_done)
end

function M.close_view()
  if view_open() then
    pcall(vim.api.nvim_buf_delete, V.buf, { force = true })
  end
  V.buf, V.context = nil, nil
end

--- Open the inbox view below `anchor_win` (the dashboard's window, never
--- in it), or reuse it; select the item of `pane_id` when given.
function M.open_view(pane_id, anchor_win)
  V.anchor = anchor_win
  if pane_id then
    V.sel = pane_id
  end
  if view_open() then
    local win = vim.fn.bufwinid(V.buf)
    if win == -1 then
      win = vim.api.nvim_open_win(V.buf, true, { split = 'below', win = anchor_win or -1 })
      vim.w[win].specforge_aux = true
      ui.view_window(win)
    end
    vim.api.nvim_set_current_win(win)
    V.placed = nil
    M._render_view()
    return V.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://inbox')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('j', function() M.move(1) end, 'Next item')
  map('k', function() M.move(-1) end, 'Previous item')
  for n = 1, 9 do
    map(tostring(n), function() M.answer_choice(n) end, 'Answer with choice ' .. n)
  end
  map('t', function() M.answer_text() end, 'Answer with free text, or reply to a waiting agent')
  map('y', function() M.accept_selected() end, "Accept the judge's proposal")
  map('m', function() M.learn_selected() end, 'Save a reply rule for questions like this')
  map('s', M.skip_selected, 'Skip or unskip the item')
  map('f', function() M.focus_selected() end, "Open the item's pane in Herdr")
  map('L', function()
    local anchor = V.anchor and vim.api.nvim_win_is_valid(V.anchor) and V.anchor or nil
    audit.open_view({}, anchor)
  end, 'Open the audit trail')
  map('q', M.close_view, 'Close the inbox view')
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      if V.buf == buf then
        V.buf, V.context = nil, nil
      end
    end,
  })
  V.buf = buf
  local win = vim.api.nvim_open_win(buf, true, { split = 'below', win = anchor_win or -1 })
  vim.w[win].specforge_aux = true
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', list = false }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
  ui.view_window(win)
  ui.on_resize(buf, M._render_view) -- Feature 019 (R6)
  M._render_view()
  return buf
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

--- The dashboard closed while the watcher takes over (Feature 007, R5):
--- close the inbox and audit views and stop the 1-second re-reads. Items,
--- hidden records, markers and delivery watches (with their timers) stay.
function M.close_views()
  I.active = false
  stop_tick()
  M.close_view()
  audit.close_view()
  local rules = package.loaded['specforge.rules']
  if rules then
    rules.close_view()
  end
end

--- Herdr's connection changed hands (dashboard <-> watcher, R5): requests
--- still in flight were cancelled and never call back. Release a send that
--- was waiting for one, and read again what was being read.
function M.handover()
  I.sending = false
  for _, it in pairs(I.items) do
    it.reading, it.sending = false, nil
  end
  sends_ended() -- 018 Review 2 L2: re-judges that became due during the send
  for _, rec in pairs(I.hidden) do
    if rec.reading then
      rec.reading = false
      rec.reads = rec.reads - 1
      read_waiting_rec(rec)
    end
  end
end

--- Nothing watches any more: stop the timers (a pending watch writes
--- nothing), forget every item and close the inbox and audit views.
function M.stop()
  I.gen = I.gen + 1
  I.active, I.sending = false, false
  stop_tick()
  for _, w in pairs(I.watches) do
    if w.timer and not w.timer:is_closing() then
      w.timer:stop()
      w.timer:close()
    end
  end
  I.items, I.watches, I.hidden, I.last_state = {}, {}, {}, {}
  I.follows = {} -- Feature 019
  stop_follow_watch()
  -- Feature 018: the rules watch and its listener go with the watcher.
  if I.rules_off then
    I.rules_off()
    I.rules_off = nil
  end
  local rules_mod = package.loaded['specforge.rules']
  if rules_mod then
    rules_mod.unwatch()
  end
  local policy = package.loaded['specforge.policy']
  if policy then
    policy.clear()
  end
  -- 014 Review 1 L2: a Neovim that no longer watches gives the judge up.
  local judgelock = package.loaded['specforge.judgelock']
  if judgelock then
    judgelock.release()
  end
  M.close_view()
  audit.close_view()
  local rules = package.loaded['specforge.rules']
  if rules then
    rules.close_view()
  end
end

return M
