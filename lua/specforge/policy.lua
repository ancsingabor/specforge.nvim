-- The continue policy (Feature 007, specs/007-waiting-agents/research.md
-- R7–R9; data model: Continue policy settings, Policy decision). Optional
-- and per project, with modes off (the default), show and auto, read only
-- from vim.g.specforge.policy, never from a file in a repository.
--
-- For each new waiting item: a swappable labeller proposes "continuation"
-- or "real decision" (it only proposes, constitution IV); the facts come
-- from the feature's Spec Kit files (observer.feature_facts); the history
-- comes from the audit trail (audit.history); and the pure rule decide()
-- gives "send" or "ask". Show mode records and shows what it would do. Auto
-- mode sends, after fresh checks and through the inbox's send path, the
-- one text the policy can ever send: the developer's own reply,
-- settings.reply. No labeller, provider or agent text ever goes into it.
local uv = vim.uv
local audit = require('specforge.audit')
local agents = require('specforge.agents')
local observer = require('specforge.observer')
local inbox = require('specforge.inbox')

local M = {}

M.DEFAULT_REPLY = 'Yes, continue with the next task in tasks.md.'
M.RULE = 'continue-v1'
M.MAX_REPLY = 500
M.MAX_QUESTION = 500
M.MAX_TASK = 200
M.MAX_REASON = 200
M.RECENT_MS = 600000 -- "Policy replied" lines stay 10 minutes
M.LABELLERS = { rules = 'specforge.labellers.rules', ai = 'specforge.labellers.ai' }

local P = {
  warned = {}, -- project -> true: the "policy off" notice was shown (once per session)
  audit_warned = false, -- the "could not write the audit trail" notice was shown
  recent = {}, -- automatic replies of the last 10 minutes: {agent, feature, time}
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
  P.warned, P.audit_warned = {}, false
  M.clear()
end

---------------------------------------------------------------------------
-- Settings (T027, R9)
---------------------------------------------------------------------------

local function g_policy()
  local g = type(vim.g.specforge) == 'table' and vim.g.specforge.policy or nil
  return type(g) == 'table' and g or {}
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

--- A reply the policy may send: one line of 1–500 characters with no
--- control character.
local function valid_reply(r)
  return type(r) == 'string' and r ~= '' and vim.fn.strchars(r) <= M.MAX_REPLY and not r:find('%c')
    and not r:find('\194[\128-\159]') and not r:find('\226\128[\168\169]')
end

--- The settings of the project at `project` (or its main checkout `main`):
--- {mode, reply, labeller, label_timeout_ms, max_consecutive, notify}, or
--- {mode = 'off', invalid = why} when a setting is invalid.
function M.settings(project, main)
  local g = g_policy()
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
  if entry.reply ~= nil and not valid_reply(entry.reply) then
    return invalid('the reply must be one line of 1–500 characters')
  end
  if mode == 'auto' and entry.reply == nil then
    return invalid('auto mode needs your own reply')
  end
  local labeller = entry.labeller == nil and 'rules' or entry.labeller
  if type(labeller) ~= 'string' or labeller == '' then
    return invalid('the labeller must be rules, ai or a module name')
  end
  for _, k in ipairs({ 'label_timeout_ms', 'max_consecutive' }) do
    if g[k] ~= nil and not positive_int(g[k]) then
      return invalid(k .. ' must be a positive integer')
    end
  end
  if g.notify ~= nil and type(g.notify) ~= 'boolean' then
    return invalid('notify must be true or false')
  end
  return {
    mode = mode, reply = entry.reply or M.DEFAULT_REPLY, labeller = labeller,
    label_timeout_ms = g.label_timeout_ms or 10000, max_consecutive = g.max_consecutive or 5,
    notify = g.notify ~= false,
  }
end

--- "Continue policy off for <project>: <why>", once per project per session.
local function warn_off(project, why)
  local key = project or '(unregistered)'
  if P.warned[key] then
    return
  end
  P.warned[key] = true
  local name = project and vim.fs.basename(project) or '(unregistered)'
  vim.notify('SpecForge: Continue policy off for ' .. name .. ': ' .. why, vim.log.levels.WARN)
end

---------------------------------------------------------------------------
-- Labellers (T028, contracts/labeller.md)
---------------------------------------------------------------------------

--- The labeller module, or nil and why it is invalid.
function M.load_labeller(name)
  local mod = M.LABELLERS[name] or name
  local ok, l = pcall(require, mod)
  if not ok then
    return nil, 'labeller ' .. agents.sanitize(name) .. ' could not be loaded'
  end
  if type(l) ~= 'table' or type(l.name) ~= 'string' or type(l.label) ~= 'function' then
    return nil, 'labeller ' .. agents.sanitize(name) .. ' does not have the labeller shape'
  end
  return l
end

local function cut(s, n)
  if vim.fn.strchars(s) > n then
    return vim.fn.strcharpart(s, 0, n - 1) .. '…'
  end
  return s
end

local function clean_text(s, n)
  return cut(audit.mask(audit.clean(s)), n)
end

--- Run a labeller with a time limit. input = {question, next_task, kind}
--- (masked here). cb({label, reason, labeller}): label is continuation,
--- real_decision, unknown (an invalid result) or error, with the error's
--- code labeller_error or labeller_timeout. Only the first outcome counts.
function M.run_label(labeller, input, timeout_ms, cb)
  local name = agents.sanitize(labeller.name)
  local done, timer, handle = false, nil, nil
  local function finish(label, reason, code)
    if done then
      return
    end
    done = true
    if timer and not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    cb({ label = label, reason = reason, labeller = name, code = code })
  end
  local function once(result, err)
    vim.schedule(function()
      if result == nil and err ~= nil then
        return finish('error', 'the labeller failed: ' .. clean_text(tostring(err), M.MAX_REASON), 'labeller_error')
      end
      local valid = type(result) == 'table' and (result.label == 'continuation' or result.label == 'real_decision')
        and type(result.reason) == 'string' and vim.trim(result.reason) ~= ''
      if valid then
        for k in pairs(result) do
          if k ~= 'label' and k ~= 'reason' then
            valid = false
          end
        end
      end
      if not valid then
        return finish('unknown', 'the labeller gave an invalid result')
      end
      finish(result.label, (clean_text(result.reason, M.MAX_REASON):gsub('\n', ' ')))
    end)
  end
  local safe = {
    question = clean_text(input.question or '', M.MAX_QUESTION),
    next_task = input.next_task and clean_text(input.next_task, M.MAX_TASK) or nil,
    kind = agents.sanitize(input.kind),
  }
  timer = uv.new_timer()
  timer:start(timeout_ms, 0, function()
    vim.schedule(function()
      if done then
        return
      end
      if type(handle) == 'table' and type(handle.cancel) == 'function' then
        pcall(handle.cancel, handle)
      end
      finish('error', 'the labeller did not answer within ' .. timeout_ms .. ' ms', 'labeller_timeout')
    end)
  end)
  local ok, h = pcall(labeller.label, safe, once)
  if not ok then
    return finish('error', 'the labeller failed: ' .. clean_text(tostring(h), M.MAX_REASON), 'labeller_error')
  end
  handle = h
end

---------------------------------------------------------------------------
-- The rule (T030, R8): pure, no I/O
---------------------------------------------------------------------------

local function task_key(task)
  return task and (task.id or task.text) or nil
end

--- decide(settings, label, facts, history) → {outcome = 'send', reply} or
--- {outcome = 'ask', reason_code}.
function M.decide(settings, label, facts, history)
  local function ask(code)
    return { outcome = 'ask', reason_code = code }
  end
  if not settings or settings.invalid or (settings.mode ~= 'show' and settings.mode ~= 'auto') then
    return ask('settings_invalid')
  end
  if label.label == 'real_decision' then
    return ask('label_decision')
  elseif label.label == 'unknown' then
    return ask('label_unknown')
  elseif label.label ~= 'continuation' then
    return ask(label.code == 'labeller_timeout' and 'labeller_timeout' or 'labeller_error')
  end
  if not facts or facts.feature == nil then
    return ask('feature_unknown')
  end
  if facts.phase ~= 'Task list present' then
    return ask('not_implementing')
  end
  if facts.next_task == nil then
    return ask('no_next_task')
  end
  if history.auto_tasks[task_key(facts.next_task)] then
    return ask('task_already_replied')
  end
  if history.auto_since_dev >= settings.max_consecutive then
    return ask('consecutive_limit')
  end
  return { outcome = 'send', reply = settings.reply }
end

---------------------------------------------------------------------------
-- Display (contracts/dashboard.md)
---------------------------------------------------------------------------

local function mode_text(mode)
  return mode == 'show' and 'show only' or tostring(mode)
end

--- The show-only proposal of an item, or nil.
function M.proposal(it)
  local d = type(it.decision) == 'table' and it.decision or nil
  if d and d.outcome == 'proposed' and d.id then
    return d
  end
end

--- The suffix of an item's dashboard line.
function M.suffix(it)
  local d = it.decision
  if type(d) ~= 'table' then
    return ''
  end
  if d.outcome == 'proposed' then
    return ' → would send'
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

--- The policy lines of a waiting item's details (none when mode is off).
function M.lines(it)
  local d = it.decision
  if d == nil then
    return {}
  end
  if d == 'pending' then
    return { 'Policy: labelling…' }
  end
  local out = {}
  if d.outcome == 'proposed' then
    out[1] = 'Policy (show only): would send "' .. agents.sanitize(d.reply) .. '"'
  elseif d.outcome == 'sent' then
    out[1] = 'Policy (auto): sent "' .. agents.sanitize(d.reply) .. '"'
  else
    out[1] = 'Policy (' .. mode_text(d.mode) .. '): asks you — ' .. audit.reason_text(d.reason_code)
  end
  if d.label then
    out[#out + 1] = '  label: ' .. d.label .. ' · reason (from ' .. agents.sanitize(d.labeller) .. ', derived): '
      .. agents.sanitize(d.reason)
  end
  if d.label then
    out[#out + 1] = '  ' .. facts_line(d.facts)
  end
  return out
end

---------------------------------------------------------------------------
-- The decision flow (T030, T033, T034)
---------------------------------------------------------------------------

--- The facts as stored: the data model fields only.
local function stored_facts(f)
  if not f then
    return nil
  end
  return { feature = f.feature, workspace = f.workspace, phase = f.phase, tasks_path = f.tasks_path,
    next_task = f.next_task, error = f.error }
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
  vim.notify('SpecForge: Continue policy: could not write the audit trail (' .. tostring(err) .. ').',
    vim.log.levels.ERROR)
end

--- The policy table of a record.
local function policy_table(s, outcome, code, label, facts)
  return { mode = s.mode, rule = M.RULE, outcome = outcome, reason_code = code, label = label.label,
    reason = label.reason, labeller = label.labeller, facts = stored_facts(facts) }
end

--- Append a `decision` record and show it on the item. Returns true, or
--- marks the item "asked: audit_unwritable" when the record cannot be
--- written (no proposal is shown without its record).
local function record_decision(it, s, outcome, code, label, facts)
  local rec = inbox.waiting_base(it)
  rec.id, rec.type = audit.new_id(), 'decision'
  rec.policy = policy_table(s, outcome, code, label, facts)
  local ok, err = audit.append(it.project, rec)
  if not ok then
    it.decision = { mode = s.mode, outcome = 'asked', reason_code = 'audit_unwritable', label = label.label,
      reason = label.reason, labeller = label.labeller, facts = facts }
    audit_warn(err)
    inbox.changed()
    return false
  end
  it.decision = { mode = s.mode, outcome = outcome, reason_code = code, label = label.label, reason = label.reason,
    labeller = label.labeller, facts = facts, reply = s.reply, id = rec.id }
  inbox.changed()
  return true
end

--- Ask the developer in auto mode: a record, the marking and a notice.
local function auto_ask(it, s, code, label, facts)
  local ok = record_decision(it, s, 'asked', code, label, facts)
  notify(s, 'Policy asks you about ' .. it.agent_name .. ': ' .. audit.reason_text(ok and code or 'audit_unwritable'))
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

--- Auto mode, outcome "send": read everything again, then send the fixed
--- reply through the inbox's send path.
local function auto_send(it, label)
  local s = M.settings(it.project, it.main)
  if s.mode ~= 'auto' then
    it.decision = nil -- switched off: nothing recorded, nothing sent
    return inbox.changed()
  end
  observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
    if not inbox.alive(it) then
      return
    end
    facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
    local hist = audit.history(it.project, { terminal_id = it.terminal_id, session = it.session })
    local d = M.decide(s, label, facts, hist)
    if d.outcome ~= 'send' then
      return auto_ask(it, s, d.reason_code, label, facts)
    end
    -- Turning auto mode off stops sends at once, also for listed items.
    s = M.settings(it.project, it.main)
    if s.mode ~= 'auto' then
      it.decision = nil
      return inbox.changed()
    end
    local pol = policy_table(s, 'send', nil, label, facts)
    inbox._send_reply(it, s.reply, { by = 'policy', via = 'policy', policy = pol, action = 'policy.reply' },
      function(outcome)
        if not inbox.alive(it) and outcome ~= 'sent' then
          return
        end
        if outcome == 'sent' then
          it.decision = { mode = 'auto', outcome = 'sent', label = label.label, reason = label.reason,
            labeller = label.labeller, facts = facts, reply = s.reply }
          P.recent[#P.recent + 1] = { agent = it.agent_name, feature = it.feature, time = uv.now() }
          M.recent = P.recent
          notify(s, 'Policy replied to ' .. it.agent_name .. ': ' .. agents.sanitize(s.reply))
          inbox.changed()
        elseif outcome == 'action_busy' or outcome == 'busy' then
          auto_ask(it, s, 'action_busy', label, facts)
        elseif outcome == 'not_written' then
          it.decision = { mode = 'auto', outcome = 'asked', reason_code = 'audit_unwritable', label = label.label,
            reason = label.reason, labeller = label.labeller, facts = facts }
          notify(s, 'Policy asks you about ' .. it.agent_name .. ': ' .. audit.reason_text('audit_unwritable'))
          inbox.changed()
        else
          -- Refused by a fresh check (recorded by the send path with the
          -- policy table), failed or not taken: the developer decides.
          local code = outcome:match('^refused:(.+)$') or outcome
          it.decision = { mode = 'auto', outcome = 'asked', reason_code = code, label = label.label,
            reason = label.reason, labeller = label.labeller, facts = facts }
          notify(s, 'Policy asks you about ' .. it.agent_name .. ': ' .. audit.reason_text(code))
          inbox.changed()
        end
      end)
  end)
end

--- Called once for each new waiting item (inbox.lua).
function M.on_item(it)
  local s = M.settings(it.project, it.main)
  if s.invalid then
    warn_off(it.project, s.invalid)
  end
  if s.mode == 'off' then
    return -- no labeller, no provider call, no marking
  end
  local labeller, why = M.load_labeller(s.labeller)
  if not labeller then
    return warn_off(it.project, why)
  end
  local agent = { terminal_id = it.terminal_id, session = it.session }
  local before = audit.history(it.project, agent).decided[it.completion]
  if before then
    -- Decided before a restart: never again, but show what was decided
    -- (dogfooding finding D2).
    local p = type(before) == 'table' and before.policy or nil
    if type(p) == 'table' and (p.outcome == 'proposed' or p.outcome == 'asked') then
      it.decision = { mode = p.mode, outcome = p.outcome, reason_code = p.reason_code, label = p.label,
        reason = p.reason, labeller = p.labeller, facts = p.facts, id = before.id,
        reply = p.outcome == 'proposed' and s.reply or nil }
      inbox.changed()
    end
    return
  end
  it.decision = 'pending'
  inbox.changed()
  observer.feature_facts(it.workspace, it.feature_id, function(facts, ferr)
    if not inbox.alive(it) then
      return
    end
    facts = facts or { feature = it.feature_id, workspace = it.workspace, error = ferr }
    local input = { question = it.wparse.question, next_task = facts.next_task and facts.next_task.text or nil,
      kind = it.kind }
    M.run_label(labeller, input, s.label_timeout_ms, function(label)
      if not inbox.alive(it) then
        return
      end
      local now = M.settings(it.project, it.main)
      if now.mode == 'off' or now.mode ~= s.mode then
        it.decision = nil -- switched while labelling: nothing recorded
        return inbox.changed()
      end
      s = now
      local d = M.decide(s, label, facts, audit.history(it.project, agent))
      if s.mode == 'show' then
        record_decision(it, s, d.outcome == 'send' and 'proposed' or 'asked', d.reason_code, label, facts)
      elseif d.outcome == 'ask' then
        auto_ask(it, s, d.reason_code, label, facts)
      else
        auto_send(it, label)
      end
    end)
  end)
end

return M
