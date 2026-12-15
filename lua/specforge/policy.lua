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
    facts = { feature = facts.feature, phase = facts.phase,
      next_task = facts.next_task and facts.next_task.text or nil },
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

local function facts_line(f)
  if not f then
    return 'facts: could not be read'
  end
  if f.error then
    return 'facts: could not be read (' .. agents.sanitize(f.error) .. ')'
  end
  if f.feature == nil then
    return 'facts: the feature is unknown'
  end
  local t = 'none (tasks.md has no unchecked task)'
  if f.next_task then
    local id, text = f.next_task.id, f.next_task.text
    t = (id and text:sub(1, #id) ~= id) and (id .. ' ' .. text) or text
  end
  return 'facts: phase ' .. tostring(f.phase) .. ' · next task ' .. t
end

--- The judge lines of a waiting item's details (none when the judge is off).
function M.lines(it)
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

---------------------------------------------------------------------------
-- The decision flow (T057, T058)
---------------------------------------------------------------------------

--- The facts as stored: the data model fields only.
local function stored_facts(f)
  if not f then
    return nil
  end
  return { feature = f.feature, workspace = f.workspace, phase = f.phase, tasks_path = f.tasks_path,
    next_task = f.next_task, error = f.error }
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
    reason = result.reason, kind = result.kind, facts = stored_facts(facts) }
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
  return true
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
  return h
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

--- Called by the inbox once per finished turn of a project with the judge
--- on (R13). cb(result): nil when no judge can run; {status = 'restored',
--- record} when the turn was decided before a restart (never judged
--- again); otherwise the judge's result with the facts.
function M.judge_turn(it, lines, adapter_parse, cb)
  local s = M.settings(it.project, it.main)
  local judge = s.judge and M.load_judge(s.judge)
  if not judge or (s.mode ~= 'show' and s.mode ~= 'auto') then
    return cb(nil)
  end
  local before = history_of(it).decided[it.completion]
  if before then
    return cb({ status = 'restored', record = type(before) == 'table' and before or nil })
  end
  it.judge_mode = s.mode
  observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
    facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
    local input = M.build_input(it, lines, adapter_parse, facts)
    M.run_judge(judge, input, s.timeout_ms, function(result)
      result.facts = facts
      cb(result)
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
  else
    auto_send(it, result, d.rule)
  end
end

return M
