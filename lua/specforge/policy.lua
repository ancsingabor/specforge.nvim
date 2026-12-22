-- The judge and its decisions (Feature 007, amended after dogfooding:
-- specs/007-waiting-agents/research.md R13–R20; data model: Judge settings,
-- Judge result, Judge decision). Optional and per project, with modes off
-- (the default), show and auto, read only from vim.g.specforge.judge,
-- never from a file in a repository.
--
-- For each finished turn of a project with the judge on, a swappable judge
-- (contracts/judge.md) reads the end of the screen and says whether the
-- agent asks something, what, and which of the developer's reply rules
-- fits (specforge.rules), or none. It only points (constitution IV): the
-- pure rule decide() checks the result against the rules, the artifact
-- facts (observer.feature_facts) and the history from the audit trail
-- (audit.history), and gives "reply" or "ask". Show mode records and shows
-- what it would do. Auto mode sends, after fresh checks and through the
-- inbox's send path, the one text it can ever send: the reply of the rule,
-- read again from its file. No judge, provider or agent text goes into it.
-- Feature 018 (specs/018-judge-and-rules-correctness): the facts tell the
-- task states apart (tasks_text), the judge gets the adapter's reading of
-- the input box as a fact, a rules change judges covered waiting items
-- again once (rules_changed), an item of no known project says the judge
-- is off for it, and `m` can ask the `ai` judge for a kind (suggest_kind).
local uv = vim.uv
local audit = require('specforge.audit')
local agents = require('specforge.agents')
local observer = require('specforge.observer')
local inbox = require('specforge.inbox')
local rules = require('specforge.rules')

local M = {}

M.MAX_QUESTION = 500
M.MAX_REASON = 200
M.MAX_KIND = 200
M.WHOLE = 100000 -- Feature 019: the judge block shows what is stored, uncut
M.SCREEN_LINES = 40
M.RECENT_MS = 600000 -- "Judge replied" lines stay 10 minutes
M.JUDGES = { ai = 'specforge.judges.ai', fixed = 'specforge.judges.fixed' }
M.RENAMED = 'vim.g.specforge.policy was renamed to judge; reply and labeller are now rules (see the rules view, R '
  .. 'on the dashboard).'

local P = {
  warned = {}, -- project -> true: the "judge off" notice was shown (once per session)
  renamed_warned = false, -- the "policy was renamed" notice was shown
  audit_warned = false, -- the "could not write the audit trail" notice was shown
  recent = {}, -- automatic replies of the last 10 minutes: {agent, feature, rule, time}
}
M._state = P
M.recent = P.recent

--- Forget the per-session state that belongs to the inbox's items
--- (inbox.stop()). The once-per-session notices stay.
function M.clear()
  P.recent = {}
  M.recent = P.recent
end

--- Tests only: forget everything.
function M._reset()
  P.warned, P.renamed_warned, P.audit_warned = {}, false, false
  rules._reset()
  M.clear()
end

---------------------------------------------------------------------------
-- Settings (T054, R18)
---------------------------------------------------------------------------

local function g_all()
  return type(vim.g.specforge) == 'table' and vim.g.specforge or {}
end

local function canonical(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local p = vim.fn.expand(path)
  p = uv.fs_realpath(p) or vim.fn.resolve(p)
  return (p:gsub('(.)/$', '%1'))
end

local function positive_int(v)
  return type(v) == 'number' and v > 0 and v == math.floor(v)
end

--- The judge settings of the project at `project` (or its main checkout
--- `main`): {mode, judge, timeout_ms, max_consecutive, notify}, or
--- {mode = 'off', invalid = why} when a setting is invalid, or {mode =
--- 'off', renamed = true} when only the first version's `policy` is set.
function M.settings(project, main)
  local all = g_all()
  if all.judge == nil and all.policy ~= nil then
    return { mode = 'off', renamed = true }
  end
  local g = type(all.judge) == 'table' and all.judge or {}
  local function invalid(why)
    return { mode = 'off', invalid = why }
  end
  local entry
  local projects = type(g.projects) == 'table' and g.projects or {}
  local want, want_main = canonical(project), canonical(main)
  for k, v in pairs(projects) do
    local ck = canonical(k)
    if ck and (ck == want or (want_main and ck == want_main)) then
      if entry == nil or ck == want then
        entry = v
      end
    end
  end
  if entry == nil then
    return { mode = 'off' }
  end
  if type(entry) ~= 'table' then
    return invalid('the project setting is not a table')
  end
  local mode = entry.mode == nil and 'off' or entry.mode
  if mode ~= 'off' and mode ~= 'show' and mode ~= 'auto' then
    return invalid('unknown mode ' .. agents.sanitize(tostring(mode)))
  end
  if mode == 'off' then
    return { mode = 'off' }
  end
  local judge = entry.judge == nil and 'ai' or entry.judge
  if type(judge) ~= 'string' or judge == '' then
    return invalid('the judge must be ai, fixed or a module name')
  end
  for _, k in ipairs({ 'timeout_ms', 'max_consecutive' }) do
    if g[k] ~= nil and not positive_int(g[k]) then
      return invalid(k .. ' must be a positive integer')
    end
  end
  if g.notify ~= nil and type(g.notify) ~= 'boolean' then
    return invalid('notify must be true or false')
  end
  return { mode = mode, judge = judge, timeout_ms = g.timeout_ms or 15000, max_consecutive = g.max_consecutive or 5,
    notify = g.notify ~= false }
end

--- "Judge off for <project>: <why>", once per project per session.
local function warn_off(project, why)
  local key = project or '(unregistered)'
  if P.warned[key] then
    return
  end
  P.warned[key] = true
  local name = project and vim.fs.basename(project) or '(unregistered)'
  vim.notify('SpecForge: Judge off for ' .. name .. ': ' .. why, vim.log.levels.WARN)
end

--- The judge module, or nil and why it is invalid.
function M.load_judge(name)
  local mod = M.JUDGES[name] or name
  local ok, j = pcall(require, mod)
  if not ok then
    return nil, 'judge ' .. agents.sanitize(name) .. ' could not be loaded'
  end
  if type(j) ~= 'table' or type(j.name) ~= 'string' or type(j.judge) ~= 'function' then
    return nil, 'judge ' .. agents.sanitize(name) .. ' does not have the judge shape'
  end
  return j
end

--- The effective mode of a project: 'off', 'show' or 'auto'. Any invalid
--- setting (also a judge that cannot be loaded) means off, with a notice.
function M.mode_for(project, main)
  local s = M.settings(project, main)
  if s.renamed then
    if not P.renamed_warned then
      P.renamed_warned = true
      vim.notify('SpecForge: ' .. M.RENAMED, vim.log.levels.WARN)
    end
    return 'off'
  end
  if s.invalid then
    warn_off(project, s.invalid)
    return 'off'
  end
  if s.mode == 'off' then
    return 'off'
  end
  local j, why = M.load_judge(s.judge)
  if not j then
    warn_off(project, why)
    return 'off'
  end
  return s.mode
end

--- The rules list key of an item: its main checkout, or its checkout.
function M.list_main(it)
  return it.main or it.project
end

---------------------------------------------------------------------------
-- Running a judge (T055, contracts/judge.md#what-the-core-accepts)
---------------------------------------------------------------------------

local function cut(s, n)
  if vim.fn.strchars(s) > n then
    return vim.fn.strcharpart(s, 0, n - 1) .. '…'
  end
  return s
end

--- Derived or agent text as stored and shown: one line, no escape or
--- control character, secrets masked, cut to n characters.
local function clean_text(s, n)
  return cut(audit.mask(agents.sanitize(s, n)), n)
end

local ALLOWED = { waiting = true, question = true, rule = true, reason = true, kind = true }

--- Why a judge's result is not acceptable, or nil.
local function invalid_result(r)
  if type(r) ~= 'table' then
    return 'not a table'
  end
  for k in pairs(r) do
    if not ALLOWED[k] then
      return 'unexpected field ' .. tostring(k)
    end
  end
  if type(r.waiting) ~= 'boolean' then
    return 'waiting is not a boolean'
  end
  if type(r.reason) ~= 'string' or vim.trim(r.reason) == '' then
    return 'reason is empty'
  end
  if r.waiting then
    if type(r.question) ~= 'string' or vim.trim(r.question) == '' then
      return 'question is empty'
    end
    if r.rule ~= nil and type(r.rule) ~= 'string' then
      return 'rule is not a string'
    end
    if r.kind ~= nil and type(r.kind) ~= 'string' then
      return 'kind is not a string'
    end
  elseif r.question ~= nil or r.rule ~= nil or r.kind ~= nil then
    return 'a turn that does not ask has a question, rule or kind'
  end
end

--- Run a judge with a time limit. cb({status = 'ok'|'invalid'|'error'|
--- 'timeout', waiting, question, rule, reason, kind, judge}). Only the
--- first outcome counts; late and repeated callbacks are ignored.
function M.run_judge(judge, input, timeout_ms, cb)
  local name = agents.sanitize(judge.name)
  local done, timer, handle = false, nil, nil
  local function finish(r)
    if done then
      return
    end
    done = true
    if timer and not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    r.judge = name
    cb(r)
  end
  local function once(result, err)
    vim.schedule(function()
      if done then
        return
      end
      if result == nil and err ~= nil then
        return finish({ status = 'error', reason = 'the judge failed: ' .. clean_text(tostring(err), M.MAX_REASON) })
      end
      local why = invalid_result(result)
      if why then
        return finish({ status = 'invalid', reason = 'the judge gave an invalid answer (' .. why .. ')' })
      end
      finish({
        status = 'ok',
        waiting = result.waiting,
        question = result.waiting and clean_text(result.question, M.MAX_QUESTION) or nil,
        rule = result.waiting and result.rule and agents.sanitize(result.rule) or nil,
        reason = clean_text(result.reason, M.MAX_REASON),
        kind = result.kind and clean_text(result.kind, M.MAX_KIND) or nil,
      })
    end)
  end
  timer = uv.new_timer()
  timer:start(timeout_ms, 0, function()
    vim.schedule(function()
      if done then
        return
      end
      if type(handle) == 'table' and type(handle.cancel) == 'function' then
        -- Feature 013: recorded as 'timed out', not 'cancelled'.
        pcall(handle.cancel, handle, 'timed out')
      end
      finish({ status = 'timeout', reason = 'the judge did not answer within ' .. timeout_ms .. ' ms' })
    end)
  end)
  local ok, h = pcall(judge.judge, input, once)
  if not ok then
    return finish({ status = 'error', reason = 'the judge failed: ' .. clean_text(tostring(h), M.MAX_REASON) })
  end
  handle = h
end

--- The judge's input (contracts/judge.md#shape): the last 40 screen lines,
--- cleaned and masked, the adapter's reading, the enabled rules' kinds
--- (never their replies), the facts and the agent kind.
function M.build_input(it, lines, adapter_parse, facts)
  local screen = {}
  for i = math.max(1, #lines - M.SCREEN_LINES + 1), #lines do
    screen[#screen + 1] = audit.mask(audit.clean(lines[i]))
  end
  local ap = type(adapter_parse) == 'table' and adapter_parse or { waiting = false, question = '' }
  local list = {}
  for _, r in ipairs(rules.enabled(M.list_main(it))) do
    list[#list + 1] = { id = r.id, kind = r.kind }
  end
  facts = facts or {}
  return {
    screen = screen,
    hint = ap.waiting and audit.mask(ap.question) or nil,
    adapter_parse = { waiting = ap.waiting == true, question = audit.mask(ap.question or '') },
    rules = list,
    -- Feature 018: the task state as one line, and the adapter's reading
    -- of the input box (contracts/judge.md, Judge input).
    facts = { feature = facts.feature, phase = facts.phase,
      next_task = facts.next_task and facts.next_task.text or nil, tasks = M.tasks_text(facts),
      input_box = facts.input_box or 'unknown' },
    kind = agents.sanitize(it.kind),
    -- Feature 013: the usage record's project; never part of the prompt.
    -- Falls back to the agent's own folder when the main checkout is unknown (Review 1 L2).
    project = it.main or it.project,
  }
end

---------------------------------------------------------------------------
-- The rule (T056, R17): pure, no I/O
---------------------------------------------------------------------------

local function task_key(task)
  return task and (task.id or task.text) or nil
end

--- decide(settings, result, rule_list, facts, history) → {outcome =
--- 'reply', rule} or {outcome = 'ask', reason_code}. rule_list holds the
--- rules of both lists, enabled or not.
function M.decide(settings, result, rule_list, facts, history)
  local function ask(code)
    return { outcome = 'ask', reason_code = code }
  end
  if result.status == 'error' then
    return ask('judge_error')
  elseif result.status == 'timeout' then
    return ask('judge_timeout')
  elseif result.status ~= 'ok' then
    return ask('judge_invalid')
  end
  if result.question_found == false then
    return ask('question_not_found')
  end
  if result.rule == nil then
    return ask('no_rule')
  end
  local rule
  for _, r in ipairs(rule_list or {}) do
    if r.id == result.rule then
      rule = r
    end
  end
  if not rule then
    return ask('rule_unknown')
  end
  if not rule.enabled then
    return ask('rule_disabled')
  end
  facts = facts or {}
  if rule.plan and facts.feature == nil then
    return ask('plan_feature_unknown')
  end
  if rule.plan and facts.next_task == nil then
    -- Feature 018 (R1): say which of the task states it is.
    local st = type(facts.tasks) == 'table' and facts.tasks.state or nil
    if st == 'no_file' or st == 'no_folder' then
      return ask('plan_no_tasks_file')
    elseif st == 'done' then
      return ask('plan_all_done')
    end
    return ask('plan_no_task')
  end
  if facts.next_task and history.auto_tasks[task_key(facts.next_task)] then
    return ask('task_already_replied')
  end
  if history.auto_since_dev >= settings.max_consecutive then
    return ask('consecutive_limit')
  end
  if history.developer_replied then
    return ask('developer_replied') -- Review 1 S1: never a second reply in a turn
  end
  if history.judge_replied then
    return ask('judge_replied') -- 018 Review 1 B1: a re-judge never replies twice in a turn
  end
  return { outcome = 'reply', rule = rule }
end

---------------------------------------------------------------------------
-- Display (T059, contracts/dashboard.md, amendment)
---------------------------------------------------------------------------

local function mode_text(mode)
  return mode == 'show' and 'show only' or tostring(mode)
end

--- The show-only proposal of an item: {reply = the rule's current reply,
--- id = the decision record}, or nil (also when the rule is gone or off).
function M.proposal(it)
  local d = type(it.decision) == 'table' and it.decision or nil
  if not (d and d.outcome == 'proposed' and d.id and type(d.rule) == 'table') then
    return nil
  end
  local r = rules.find(M.list_main(it), d.rule.id)
  if not r or not r.enabled then
    return nil
  end
  return { reply = r.reply, id = d.id, rule = r.id }
end

--- The suffix of an item's dashboard line.
function M.suffix(it)
  local d = it.decision
  if d == 'pending' then
    return ' → judging…'
  end
  if type(d) ~= 'table' then
    return ''
  end
  if d.outcome == 'proposed' then
    return ' → would reply ' .. tostring(type(d.rule) == 'table' and d.rule.id or '?')
  elseif d.outcome == 'asked' then
    return d.mode == 'auto' and ' → asked you' or ' → would ask'
  end
  return ''
end

--- Feature 018 (data model, Task facts): the task state as one line, or
--- nil for facts without `tasks` (a decision stored before 018).
function M.tasks_text(f)
  local t = type(f) == 'table' and type(f.tasks) == 'table' and f.tasks or nil
  if not t then
    return nil
  end
  if t.state == 'no_folder' then
    return 'no feature folder yet'
  elseif t.state == 'no_file' then
    return 'no tasks.md yet'
  elseif t.state == 'empty' then
    return 'tasks.md has no tasks'
  elseif t.state == 'progress' then
    return tostring(t.done) .. '/' .. tostring(t.total) .. ' done'
  elseif t.state == 'done' then
    return 'all ' .. tostring(t.total) .. ' done (' .. tostring(t.total) .. '/' .. tostring(t.total) .. ')'
  elseif t.state == 'unreadable' then
    return 'tasks.md could not be read (' .. agents.sanitize(tostring(t.reason or 'unknown reason')) .. ')'
  end
  return nil
end

local function task_label(task)
  local id, text = task.id, task.text
  return (id and text:sub(1, #id) ~= id) and (id .. ' ' .. text) or text
end

--- The facts line of the details (contracts/judge.md, Facts line).
local function facts_line(f)
  if not f then
    return 'facts: could not be read'
  end
  if f.error then
    return 'facts: could not be read (' .. agents.sanitize(f.error) .. ')'
  end
  local box = f.input_box and (' · input box ' .. agents.sanitize(tostring(f.input_box))) or ''
  if f.feature == nil then
    return 'facts: the feature is unknown' .. box
  end
  local tt = M.tasks_text(f)
  if not tt then -- a decision recorded before Feature 018
    local t = f.next_task and task_label(f.next_task) or 'none (tasks.md has no unchecked task)'
    return 'facts: phase ' .. tostring(f.phase) .. ' · next task ' .. t
  end
  local st = f.tasks.state
  if st == 'no_folder' then
    return 'facts: no feature folder yet' .. box
  end
  local out = 'facts: phase ' .. tostring(f.phase) .. ' · ' .. ((st == 'progress' or st == 'done') and 'tasks ' or '')
    .. tt
  if st == 'progress' and f.next_task then
    out = out .. ' · next task ' .. task_label(f.next_task)
  end
  return out .. box
end
M._facts_line = facts_line

--- Feature 018 (R5): whether the judge is on for at least one project.
function M.judge_used()
  local g = g_all().judge
  local projects = type(g) == 'table' and type(g.projects) == 'table' and g.projects or {}
  for k in pairs(projects) do
    if type(k) == 'string' and M.settings(k).mode ~= 'off' then
      return true
    end
  end
  return false
end

--- The judge lines of a waiting item's details (none when the judge is off).
function M.lines(it)
  -- Feature 018 (FR-012): an item of no known project says why the judge
  -- is off for it, when the developer uses the judge somewhere.
  if it.type == 'waiting' and it.project == nil and M.judge_used() then
    -- Feature 019 (FR-014): a second value, the style marks per line.
    return { 'judge: off (project unknown)' }, { { line = 0, col_start = 0, col_end = 28, group = 'SpecForgeJudge' } }
  end
  local d = it.decision
  if d == nil then
    return {}
  end
  if d == 'pending' then
    return { 'Judge: judging…' }
  end
  local out = {}
  local r = type(d.rule) == 'table' and d.rule or nil
  if d.outcome == 'proposed' and r then
    local now = M.proposal(it)
    out[1] = 'Judge (show only): would reply with ' .. r.id .. ' "' .. agents.sanitize(now and now.reply or r.reply) .. '"'
  elseif d.outcome == 'reply' and r then
    out[1] = 'Judge (auto): replied with ' .. r.id .. ' "' .. agents.sanitize(r.reply) .. '"'
  else
    out[1] = 'Judge (' .. mode_text(d.mode) .. '): asks you — ' .. audit.reason_text(d.reason_code)
  end
  if r and d.outcome ~= 'asked' then
    out[#out + 1] = '  rule ' .. r.id .. ': ' .. agents.sanitize(r.kind, M.MAX_KIND)
  end
  if d.reason then
    out[#out + 1] = '  reason (from ' .. agents.sanitize(d.judge or '?') .. ', derived): ' .. agents.sanitize(d.reason, M.MAX_REASON)
  end
  if d.outcome == 'asked' and d.kind then
    out[#out + 1] = '  suggested kind (derived): ' .. agents.sanitize(d.kind, M.MAX_KIND)
  end
  if d.facts then
    out[#out + 1] = '  ' .. facts_line(d.facts)
  end
  return out
end

--- Feature 019 (FR-017, FR-018): the judge's part of a waiting item's
--- details, from the same data as M.lines, as entries {label, text, marks}:
--- marks are {col_start, col_end, group} relative to `text`. Nothing is cut
--- beyond what is stored; the view wraps each entry. The verdict has no
--- label. An empty list when the judge says nothing.
function M.block(it)
  local ui = require('specforge.ui')
  if it.type == 'waiting' and it.project == nil and M.judge_used() then
    return { { text = 'judge: off (project unknown)', marks = { { 0, 28, ui.JUDGE } } } }
  end
  local d = it.decision
  if d == nil then
    return {}
  end
  if d == 'pending' then
    return { { text = 'judging…', marks = {} } }
  end
  local out = {}
  local r = type(d.rule) == 'table' and d.rule or nil
  local mode = tostring(d.mode or '?')
  local function verdict(rest_before, rule, rest_after)
    local text = mode .. ' · ' .. rest_before
    local marks = { { 0, #mode, ui.JUDGE } }
    if rule then
      local id, rm = ui.rule_ref(rule, rule.list)
      marks[#marks + 1] = { #text, #text + #rule.id, ui.JUDGE }
      for _, m in ipairs(rm) do
        marks[#marks + 1] = { #text + m.col_start, #text + m.col_end, m.group }
      end
      text = text .. id
    end
    return { text = text .. (rest_after or ''), marks = marks }
  end
  if d.outcome == 'proposed' and r then
    local now = M.proposal(it)
    out[1] = verdict('would reply with ', r, ' "' .. agents.sanitize(now and now.reply or r.reply, M.WHOLE) .. '"')
  elseif d.outcome == 'reply' and r then
    out[1] = verdict('replied with ', r, ' "' .. agents.sanitize(r.reply, M.WHOLE) .. '"')
  else
    out[1] = verdict('asks you — ' .. audit.reason_text(d.reason_code))
  end
  if r and d.outcome ~= 'asked' then
    local id, rm = ui.rule_ref(r, r.list)
    local marks = { { 0, #r.id, ui.JUDGE } }
    for _, m in ipairs(rm) do
      marks[#marks + 1] = { m.col_start, m.col_end, m.group }
    end
    out[#out + 1] = { label = 'rule ' .. id .. ':', text = agents.sanitize(r.kind, M.WHOLE), marks = {}, label_marks = marks }
  end
  if d.reason then
    out[#out + 1] = { label = 'reason (from ' .. agents.sanitize(d.judge or '?') .. ', derived):',
      text = agents.sanitize(d.reason, M.WHOLE), marks = {} }
  end
  if d.outcome == 'asked' and d.kind then
    out[#out + 1] = { label = 'suggested kind (derived):', text = agents.sanitize(d.kind, M.WHOLE), marks = {} }
  end
  if d.facts then
    out[#out + 1] = { label = 'facts:', text = (facts_line(d.facts):gsub('^facts: ', '')), marks = {} }
  end
  return out
end

---------------------------------------------------------------------------
-- The decision flow (T057, T058)
---------------------------------------------------------------------------

--- The facts as stored: the data model fields only.
local function stored_facts(f)
  if not f then
    return nil
  end
  return { feature = f.feature, workspace = f.workspace, phase = f.phase, tasks_path = f.tasks_path,
    next_task = f.next_task, error = f.error, tasks = f.tasks, input_box = f.input_box }
end

local function stored_rule(r)
  return r and { list = r.list, id = r.id, kind = r.kind, reply = r.reply, plan = r.plan } or nil
end

local function notify(s, text)
  if s.notify then
    vim.notify('SpecForge: ' .. text, vim.log.levels.INFO)
  end
end

local function audit_warn(err)
  if P.audit_warned then
    return
  end
  P.audit_warned = true
  vim.notify('SpecForge: Judge: could not write the audit trail (' .. tostring(err) .. ').', vim.log.levels.ERROR)
end

--- The judge table of a record and of the item (data model: Judge decision).
local function judge_table(mode, outcome, code, result, rule, facts)
  return { mode = mode, judge = result.judge, outcome = outcome, reason_code = code, rule = stored_rule(rule),
    reason = result.reason, kind = result.kind, facts = stored_facts(facts), rejudge = result.rejudge }
end

--- Append a `decision` record and show it on the item. Returns true, or
--- marks the item "asked: audit_unwritable" when the record cannot be
--- written (no proposal is shown without its record).
local function record_decision(it, s, outcome, code, result, rule, facts)
  local rec = inbox.waiting_base(it)
  rec.id, rec.type = audit.new_id(), 'decision'
  rec.judge = judge_table(s.mode, outcome, code, result, rule, facts)
  local ok, err = audit.append(it.project, rec)
  if not ok then
    it.decision = judge_table(s.mode, 'asked', 'audit_unwritable', result, nil, facts)
    audit_warn(err)
    inbox.changed()
    return false
  end
  it.decision = judge_table(s.mode, outcome, code, result, rule, facts)
  it.decision.id = rec.id
  inbox.changed()
  vim.schedule(function()
    inbox._rejudge_after(it) -- Feature 018: a rules change that came meanwhile
  end)
  return true
end

--- A turn the judge read but did not list (dogfooding 019): the judge said
--- the agent is not waiting (outcome `not_waiting`), or the judge failed
--- while the adapter read no question (outcome `failed`, with the error's
--- code). Only a record, so every judged turn can be traced in the audit;
--- the item stays hidden and nothing is sent.
function M.record_unlisted(it, result)
  local s = M.settings(it.project, it.main)
  local outcome, code = 'not_waiting', 'judge_not_waiting'
  if result.status ~= 'ok' then
    outcome = 'failed'
    code = M.decide(s, result, {}, result.facts, {}).reason_code
  end
  local rec = inbox.waiting_base(it, { question = '' })
  rec.id, rec.type = audit.new_id(), 'decision'
  rec.judge = judge_table(it.judge_mode or s.mode, outcome, code, result, nil, result.facts)
  local ok, err = audit.append(it.project, rec)
  if not ok then
    audit_warn(err)
  end
  return ok
end

--- Ask the developer in auto mode: a record, the marking and a notice.
local function auto_ask(it, s, code, result, facts)
  local ok = record_decision(it, s, 'asked', code, result, nil, facts)
  notify(s, 'Judge asks you about ' .. it.agent_name .. ': ' .. audit.reason_text(ok and code or 'audit_unwritable'))
end

local function prune_recent()
  local now = uv.now()
  local keep = {}
  for _, r in ipairs(P.recent) do
    if now - r.time < M.RECENT_MS then
      keep[#keep + 1] = r
    end
  end
  P.recent = keep
  M.recent = keep
end

--- Automatic replies of the last 10 minutes, newest first.
function M.recent_replies()
  prune_recent()
  local out = {}
  for i = #P.recent, 1, -1 do
    out[#out + 1] = P.recent[i]
  end
  return out
end

local function all_rules(main)
  local l = rules.lists(main)
  local out = {}
  for _, r in ipairs(l.shared.rules) do
    out[#out + 1] = r
  end
  for _, r in ipairs(l.project.rules) do
    out[#out + 1] = r
  end
  return out
end

local function history_of(it)
  local h = audit.history(it.project, { terminal_id = it.terminal_id, session = it.session })
  -- The developer already replied in this turn (Review 1 S1).
  h.developer_replied = it.developer_replied == true
    or (it.completion ~= nil and h.dev_replied[it.completion] == true)
  -- 018 Review 1 B1: the judge already sent (or began to send) in this turn.
  h.judge_replied = it.completion ~= nil and h.judge_sent[it.completion] == true
  return h
end

--- 018 Review 1 L1: `m` is open on the item, or a rule was saved for this
--- turn: the judge only asks.
local function held(it)
  return it.learning == true or (it.rejudge_hold ~= nil and it.rejudge_hold == it.completion)
end
M.held = held

--- 018 Review 2 N1: the judge already sent (or began to send) in this turn.
function M.judge_replied(it)
  return history_of(it).judge_replied
end

--- Auto mode, outcome "reply": read the mode, the rule, the facts and the
--- history again, then send the rule's reply through the inbox's send path.
local function auto_send(it, result, rule)
  local s = M.settings(it.project, it.main)
  local main = M.list_main(it)
  observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
    if not inbox.alive(it) then
      return
    end
    facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
    -- Turning auto mode off stops sends at once, also for listed items.
    s = M.settings(it.project, it.main)
    if M.mode_for(it.project, it.main) ~= 'auto' then
      return auto_ask(it, { mode = 'auto', notify = s.notify ~= false }, 'mode_changed', result, facts)
    end
    local cur = rules.find(main, rule.id)
    if not cur or not cur.enabled or cur.reply ~= rule.reply or cur.kind ~= rule.kind or cur.plan ~= rule.plan then
      return auto_ask(it, s, 'rule_changed', result, facts)
    end
    local d = M.decide(s, result, all_rules(main), facts, history_of(it))
    if d.outcome ~= 'reply' then
      return auto_ask(it, s, d.reason_code, result, facts)
    end
    if held(it) then
      return auto_ask(it, s, 'rule_being_saved', result, facts)
    end
    local tbl = judge_table('auto', 'reply', nil, result, cur, facts)
    inbox._send_reply(it, cur.reply, { by = 'judge', via = 'judge', judge = tbl, action = 'judge.reply' },
      function(outcome)
        if not inbox.alive(it) and outcome ~= 'sent' then
          return
        end
        if outcome == 'sent' then
          it.decision = tbl
          P.recent[#P.recent + 1] = { agent = it.agent_name, feature = it.feature, rule = cur.id, time = uv.now() }
          M.recent = P.recent
          notify(s, 'Judge replied to ' .. it.agent_name .. ' with ' .. cur.id .. ': ' .. agents.sanitize(cur.reply))
          inbox.changed()
          return
        end
        local code
        if outcome == 'action_busy' or outcome == 'busy' then
          return auto_ask(it, s, 'action_busy', result, facts)
        elseif outcome == 'watching' then
          -- The developer's reply is being watched (Review 1 S1(b)): record it.
          return auto_ask(it, s, 'developer_replied', result, facts)
        elseif outcome == 'not_written' then
          code = 'audit_unwritable'
        else
          -- Refused by a fresh check (recorded by the send path with the
          -- judge table), failed or not taken: the developer decides.
          code = outcome:match('^refused:(.+)$') or outcome
        end
        it.decision = judge_table('auto', 'asked', code, result, nil, facts)
        notify(s, 'Judge asks you about ' .. it.agent_name .. ': ' .. audit.reason_text(code))
        inbox.changed()
      end)
  end)
end

--- Show a decision recorded before a restart again (dogfooding finding
--- D2): the judge table, or a first-version `policy` table.
function M.restore(it, rec)
  local j = type(rec) == 'table' and rec.judge or nil
  if type(j) == 'table' and (j.outcome == 'proposed' or j.outcome == 'asked') then
    it.decision = vim.deepcopy(j)
    it.decision.id = rec.id
  else
    local p = type(rec) == 'table' and rec.policy or nil
    if type(p) == 'table' and (p.outcome == 'proposed' or p.outcome == 'asked') then
      it.decision = { mode = p.mode, outcome = 'asked', reason_code = p.reason_code or 'rule_changed',
        judge = p.labeller, reason = p.reason, facts = p.facts, id = rec.id }
    else
      it.decision = nil
    end
  end
  inbox.changed()
end

--- Feature 018 (R8, FR-023, FR-026): the adapter's reading of the input
--- box on `lines`: 'empty', 'text' or 'unknown'. A missing function, an
--- error or any other value is 'unknown'; the core never reads the box.
--- `ansi_lines` (optional) is the same screen with its colour codes, so an
--- adapter can tell dimmed suggestion text from typed text (dogfooding D1).
function M.input_box(adapter, lines, ansi_lines)
  local fn = type(adapter) == 'table' and adapter.input_box or nil
  if type(fn) ~= 'function' then
    return 'unknown'
  end
  local clean = {}
  for i, l in ipairs(lines or {}) do
    clean[i] = audit.clean(l)
  end
  local ok, v = pcall(fn, clean, ansi_lines)
  if ok and (v == 'empty' or v == 'text' or v == 'unknown') then
    return v
  end
  return 'unknown'
end

--- Feature 018 (D1): read the screen once more with its colours, then the
--- adapter's input box reading. No read for an adapter without input_box.
--- cb('empty' | 'text' | 'unknown').
function M.read_input_box(it, lines, cb)
  if type(it.adapter) ~= 'table' or type(it.adapter.input_box) ~= 'function' then
    return cb('unknown')
  end
  require('specforge.herdr').read_pane_ansi(it.pane_id, function(err, text)
    local ansi
    if not err then
      ansi = vim.split(text or '', '\n', { plain = true })
      for i, l in ipairs(ansi) do
        ansi[i] = l:gsub('\r$', '')
      end
    end
    cb(M.input_box(it.adapter, lines, ansi))
  end)
end

--- Called by the inbox once per finished turn of a project with the judge
--- on (R13). cb(result): nil when no judge can run; {status = 'restored',
--- record} when the turn was decided before a restart (never judged
--- again); otherwise the judge's result with the facts.
--- Feature 018 (R3): opts.rejudge = {cause, list, rule_record} judges the
--- turn again after a rules change; the decision record carries it.
function M.judge_turn(it, lines, adapter_parse, cb, opts)
  local s = M.settings(it.project, it.main)
  local judge = s.judge and M.load_judge(s.judge)
  if not judge or (s.mode ~= 'show' and s.mode ~= 'auto') then
    return cb(nil)
  end
  local rejudge = opts and opts.rejudge or nil
  if not rejudge then
    local before = history_of(it).decided[it.completion]
    -- Review 1 L2: a failed judge call is recorded but does not decide the
    -- turn; after a restart it is judged again.
    if type(before) == 'table' and type(before.judge) == 'table' and before.judge.outcome == 'failed' then
      before = nil
    end
    if before then
      return cb({ status = 'restored', record = type(before) == 'table' and before or nil })
    end
  end
  it.judge_mode = s.mode
  M.read_input_box(it, lines, function(box)
    observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
      facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
      facts.input_box = box
      local input = M.build_input(it, lines, adapter_parse, facts)
      M.run_judge(judge, input, s.timeout_ms, function(result)
        result.facts = facts
        result.rejudge = rejudge
        cb(result)
      end)
    end)
  end)
end

--- Feature 018 (R3, clarification 4): the rules of `list_key` ('shared' or
--- a main checkout) changed. Every covered waiting item is judged again
--- once (inbox.rejudge skips held, watched, mid-send and off items); an
--- item whose save flow is open remembers the change for a cancel.
function M.rules_changed(list_key, info)
  local cause = { cause = 'rule_change', list = list_key,
    rule_record = info and info.rule_record or vim.NIL }
  local n, tell = 0, false
  for _, it in ipairs(inbox.items()) do
    if it.type == 'waiting' and (list_key == 'shared' or rules.key_for(M.list_main(it)) == list_key) then
      if it.learning then
        it.rejudge_missed = cause
      elseif inbox.rejudge(it, cause) then
        n = n + 1
        tell = tell or M.settings(it.project, it.main).notify == true
      end
    end
  end
  if n > 0 and tell then
    notify({ notify = true }, 'Rules changed: judging ' .. n .. ' waiting item(s) again.')
  end
  return n
end

--- Feature 018 (R2): whether an AI judge is configured for the item: its
--- project judges with `ai` (show or auto), or, for an item of no known
--- project, some project does. Returns the settings to use, or nil.
function M.ai_configured(it)
  local function ai(s)
    return (s.mode == 'show' or s.mode == 'auto') and s.judge == 'ai'
  end
  if it.project ~= nil then
    local s = M.settings(it.project, it.main)
    return ai(s) and s or nil
  end
  local g = g_all().judge
  local projects = type(g) == 'table' and type(g.projects) == 'table' and g.projects or {}
  local keys = {}
  for k in pairs(projects) do
    if type(k) == 'string' then
      keys[#keys + 1] = k
    end
  end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local s = M.settings(k)
    if ai(s) then
      return s
    end
  end
  return nil
end

--- Feature 018 (contracts/judge.md, Kind-only call): one `ai` judge call
--- on the item's screen with an empty rules list, for its `kind` only.
--- cb(kind | nil). Nothing is decided, recorded as a decision or sent.
function M.suggest_kind(it, cb)
  local s = M.ai_configured(it)
  local judge = s and M.load_judge('ai')
  if not judge then
    return cb(nil)
  end
  require('specforge.herdr').read_pane(it.pane_id, 'visible', nil, function(err, text)
    if err then
      return cb(nil)
    end
    local lines = vim.split(text or '', '\n', { plain = true })
    for i, l in ipairs(lines) do
      lines[i] = l:gsub('\r$', '')
    end
    local wp = inbox.safe_read_waiting(it.adapter, lines)
    M.read_input_box(it, lines, function(box)
      observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
        facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
        facts.input_box = box
        local input = M.build_input(it, lines, wp, facts)
        input.rules = {}
        M.run_judge(judge, input, s.timeout_ms or 15000, function(result)
          cb(result.status == 'ok' and result.waiting and result.kind or nil)
        end)
      end)
    end)
  end)
end

--- Called by the inbox with the judge's result for a listed item (once per
--- turn): decide, then record (show) or reply or ask (auto).
function M.decide_item(it, result)
  if not inbox.alive(it) then
    audit.debug('judgement dropped: item no longer listed, ' .. tostring(it.key))
    return
  end
  local mode = M.mode_for(it.project, it.main)
  if mode == 'off' or mode ~= it.judge_mode then
    audit.debug('judgement dropped: mode changed while judging, ' .. tostring(it.key))
    it.decision = nil -- switched while judging: nothing recorded
    return inbox.changed()
  end
  local s = M.settings(it.project, it.main)
  local facts = result.facts
  local d = M.decide(s, result, all_rules(M.list_main(it)), facts, history_of(it))
  if s.mode == 'show' then
    record_decision(it, s, d.outcome == 'reply' and 'proposed' or 'asked', d.reason_code, result, d.rule, facts)
  elseif d.outcome == 'ask' then
    auto_ask(it, s, d.reason_code, result, facts)
  elseif held(it) then
    auto_ask(it, s, 'rule_being_saved', result, facts)
  else
    auto_send(it, result, d.rule)
  end
end

return M
