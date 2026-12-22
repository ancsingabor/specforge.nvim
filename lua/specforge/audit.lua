-- The inbox's audit trail (Feature 006, research R7 and R9; data model:
-- Audit entry). One append-only JSON Lines file per project under the
-- user's state folder. Records are only ever appended: this module has no
-- function that deletes, truncates or rewrites a file. The only agent text
-- stored is the question and its choice labels, cleaned, masked and cut to
-- 500 characters; the developer's typed answer is masked the same way.
-- Also the read-only audit view (specforge://audit).
-- Feature 007 (research R8, R10) adds optional fields on waiting items'
-- records (item, agent.completion, policy, proposal), a `decision` record
-- for the continue policy, history() for the policy's limits, and the
-- view's "automatic replies only" filter (A). 006 records read as before.
local uv = vim.uv
local registry = require('specforge.registry')

local M = {}

M.MAX_AGENT_TEXT = 500
local DIR_MODE = 448 -- 0700
local FILE_MODE = 384 -- 0600

---------------------------------------------------------------------------
-- Files
---------------------------------------------------------------------------

--- The audit folder, created with mode 0700 when missing.
function M.dir()
  local dir = vim.fn.stdpath('state') .. '/specforge/audit'
  if not uv.fs_stat(dir) then
    vim.fn.mkdir(dir, 'p', DIR_MODE)
  end
  return dir
end

--- The file of one project; agents outside every project share one file.
function M.file_for(project_path)
  local name = project_path and registry.key(project_path) or 'unregistered'
  return M.dir() .. '/' .. name .. '.jsonl'
end

---------------------------------------------------------------------------
-- Cleaning, masking and the 500-character cut (R9)
---------------------------------------------------------------------------

--- Remove escape sequences and control characters; keep \n.
function M.clean(s)
  if type(s) ~= 'string' then
    return ''
  end
  s = s:gsub('\27%[[0-?]*[ -/]*[@-~]', '') -- CSI
    :gsub('\27%][^\7\27]*\7', '') -- OSC ended by BEL
    :gsub('\27%][^\7\27]*\27\\', '') -- OSC ended by ST
    :gsub('\27.?', '') -- any other escape
    :gsub('\194[\128-\159]', '') -- C1 controls (UTF-8)
    :gsub('\r\n', '\n')
    :gsub('\t', ' ')
    :gsub('[%z\1-\9\11-\31\127]', '')
  return s
end

local MASK = '[masked]'
local PREFIXES = { 'sk%-', 'ghp_', 'gho_', 'ghs_', 'github_pat_', 'glpat%-', 'xox[abpr]%-', 'AKIA', 'AIza' }
local SECRET_KEYS = { 'password', 'passwd', 'secret', 'token', 'api_key', 'apikey', 'api-key',
  'authorization' }

local function secret_key(k)
  k = k:lower()
  for _, w in ipairs(SECRET_KEYS) do
    if k:find(w, 1, true) then
      return true
    end
  end
  -- "pass" only as a word of its own (not "passed" or "compass").
  return k == 'pass' or k:match('[_%.%-]pass$') ~= nil or k:match('^pass[_%.%-]') ~= nil
end

--- Replace text that looks like a secret with [masked] (best-effort, R9).
function M.mask(s)
  if type(s) ~= 'string' then
    return ''
  end
  -- PEM blocks, also one cut off before its END line.
  s = s:gsub('%-%-%-%-%-BEGIN[^\n]-KEY%-%-%-%-%-.-%-%-%-%-%-END[^\n]-KEY%-%-%-%-%-', MASK)
  s = s:gsub('%-%-%-%-%-BEGIN[^\n]-KEY%-%-%-%-%-.*$', MASK)
  -- JWT-like strings.
  s = s:gsub('eyJ[%w_%-]+%.eyJ[%w_%-]+%.?[%w_%-]*', MASK)
  -- Well-known token prefixes, followed by their token characters.
  for _, pre in ipairs(PREFIXES) do
    s = s:gsub('%f[%w]' .. pre .. '[%w_%-]+', MASK)
  end
  -- Bearer and Basic credentials, and passwords in URLs (Review 1 L3).
  -- A credential is at least 8 characters, so "bearer token" or "basic
  -- setup" stay as they are unless the word after looks like one.
  local function cred(pre, v)
    if #v >= 8 and (v:find('%d') or v:find('[=%+/]') or (v:find('%l') and v:find('%u'))) then
      return pre .. MASK
    end
  end
  s = s:gsub('([Bb]earer%s+)([%w%._~%+/=%-]+)', cred)
  s = s:gsub('([Bb]asic%s+)([%w%+/=]+)', cred)
  s = s:gsub('(%a[%w%+%.%-]*://[^%s/:@]+:)[^%s/@]+@', '%1' .. MASK .. '@')
  -- key=value and key: value, where the key names a secret.
  s = s:gsub('([%w_%.%-]+)(["\']?%s*[=:]%s*)(["\']?)([^%s"\',;]+)', function(k, sep, q, v)
    if secret_key(k) and v ~= MASK then
      return k .. sep .. q .. MASK
    end
  end)
  -- Long runs that mix letters and digits.
  s = s:gsub('[%w%+/_=%-]+', function(run)
    if #run >= 32 and run:find('%a') and run:find('%d') then
      return MASK
    end
  end)
  return s
end

local function chars(s)
  return vim.fn.strchars(s)
end

local function cut(s, n)
  if n <= 0 then
    return ''
  end
  if chars(s) <= n then
    return s
  end
  return vim.fn.strcharpart(s, 0, n - 1) .. '…'
end

--- Clean and mask the question and choices, then cut them so that both
--- together are at most 500 characters: the question first, then the
--- choice labels from the last one. choices = list of {id, label}.
--- Returns question, choices, shortened.
function M.fit(question, choices)
  local q = M.mask(M.clean(question))
  local cs, labels = {}, 0
  for i, c in ipairs(choices or {}) do
    local label = M.mask(M.clean(c.label)):gsub('\n', ' ')
    cs[i] = { id = M.mask(M.clean(tostring(c.id or ''))), label = label }
    labels = labels + chars(label)
  end
  local shortened = false
  if chars(q) + labels > M.MAX_AGENT_TEXT then
    shortened = true
    q = cut(q, math.max(0, M.MAX_AGENT_TEXT - labels))
    local total = chars(q) + labels
    for i = #cs, 1, -1 do
      if total <= M.MAX_AGENT_TEXT then
        break
      end
      local len = chars(cs[i].label)
      local keep = math.max(0, len - (total - M.MAX_AGENT_TEXT))
      cs[i].label = cut(cs[i].label, keep)
      total = total - len + chars(cs[i].label)
    end
  end
  return q, cs, shortened
end

---------------------------------------------------------------------------
-- Appending
---------------------------------------------------------------------------

--- 16 random hex digits.
function M.new_id()
  local ok, bytes = pcall(uv.random, 8)
  if not ok or type(bytes) ~= 'string' then
    bytes = ''
    for _ = 1, 8 do
      bytes = bytes .. string.char(math.random(0, 255))
    end
  end
  return (bytes:gsub('.', function(c)
    return string.format('%02x', c:byte())
  end))
end

local write_record -- below

--- Append one record (with v = 1 and the time) to the project's file, then
--- fsync it. Returns true, or nil and a reason.
function M.append(project_path, record)
  local ok_dir, path = pcall(M.file_for, project_path)
  if not ok_dir then
    return nil, tostring(path)
  end
  return write_record(path, record)
end

--- Feature 007 amendment: append a `rule` record of the shared rules list
--- to audit/shared-rules.jsonl, by the same rules as append.
function M.append_shared(record)
  local ok_dir, dir = pcall(M.dir)
  if not ok_dir then
    return nil, tostring(dir)
  end
  return write_record(dir .. '/shared-rules.jsonl', record)
end

write_record = function(path, record)
  local rec = vim.deepcopy(record)
  rec.v = 1
  rec.id = rec.id or M.new_id()
  rec.time = os.date('!%Y-%m-%dT%H:%M:%SZ')
  local ok_enc, line = pcall(vim.json.encode, rec)
  if not ok_enc then
    return nil, 'cannot encode the record'
  end
  local flags = bit.bor(uv.constants.O_WRONLY, uv.constants.O_APPEND, uv.constants.O_CREAT)
  local fd, err = uv.fs_open(path, flags, FILE_MODE)
  if not fd then
    return nil, tostring(err)
  end
  local n, werr = uv.fs_write(fd, line .. '\n', -1)
  local synced, serr = uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not n then
    return nil, tostring(werr)
  end
  if not synced then
    return nil, tostring(serr)
  end
  return true
end

---------------------------------------------------------------------------
-- The continue policy's history (Feature 007, research R8)
---------------------------------------------------------------------------

--- One agent's records in a project's file (agent = {terminal_id,
--- session}): auto_since_dev, the automatic replies since the developer's
--- last reply; auto_tasks, the tasks automatic replies were sent for; and
--- decided, the completion markers that already had a policy decision
--- (the last `decision` record of the turn, or true after a policy send).
function M.history(project_path, agent)
  local h = { auto_since_dev = 0, auto_tasks = {}, decided = {}, dev_replied = {}, judge_sent = {} }
  local ok, path = pcall(M.file_for, project_path)
  local f = ok and io.open(path, 'rb') or nil
  if not f then
    return h
  end
  local function norm(x)
    return x == nil and vim.NIL or x
  end
  local tid, session = norm(agent.terminal_id), norm(agent.session)
  for line in f:lines() do
    local okj, r = pcall(vim.json.decode, line)
    if okj and type(r) == 'table' and type(r.agent) == 'table' and norm(r.agent.terminal_id) == tid
      and norm(r.agent.session) == session then
      -- The judge's replies count as the first version's policy replies.
      local by_policy = r.authorized_by == 'policy' or r.authorized_by == 'judge'
      if r.type == 'authorized' then
        if by_policy then
          h.auto_since_dev = h.auto_since_dev + 1
          if r.agent.completion ~= nil and r.agent.completion ~= vim.NIL then
            h.judge_sent[r.agent.completion] = true -- 018 Review 1 B1
          end
          local t = type(r.judge) == 'table' and r.judge or (type(r.policy) == 'table' and r.policy) or nil
          local facts = t and t.facts or nil
          local task = type(facts) == 'table' and facts.next_task or nil
          if type(task) == 'table' then
            local k = type(task.id) == 'string' and task.id or task.text
            if type(k) == 'string' then
              h.auto_tasks[k] = true
            end
          end
        elseif r.authorized_by == 'developer' then
          h.auto_since_dev = 0
          if r.agent.completion ~= nil and r.agent.completion ~= vim.NIL then
            h.dev_replied[r.agent.completion] = true
          end
        end
      end
      if r.agent.completion ~= nil and r.agent.completion ~= vim.NIL
        and (r.type == 'decision' or ((r.type == 'authorized' or r.type == 'refused') and by_policy)) then
        -- The decision record itself, so the item can show it again after
        -- a restart (dogfooding finding D2); true for a policy send.
        -- Feature 018 (R3): the last decision of a turn wins (a re-judge
        -- after a rule change writes another); a policy send stays true.
        if r.type == 'decision' then
          if h.decided[r.agent.completion] ~= true then
            h.decided[r.agent.completion] = r
          end
        else
          h.decided[r.agent.completion] = true
        end
      end
    end
  end
  f:close()
  return h
end

---------------------------------------------------------------------------
-- Reading entries (T021)
---------------------------------------------------------------------------

local OUTCOMES = { sent = true, send_failed = true, confirmed = true, not_confirmed = true }

--- A line in stdpath('state')/specforge/debug.log, only when
--- vim.g.specforge.debug is true (Review 1 L4: to trace dropped judgements).
function M.debug(msg)
  local g = vim.g.specforge
  if type(g) ~= 'table' or g.debug ~= true then
    return
  end
  local dir = vim.fn.stdpath('state') .. '/specforge'
  pcall(vim.fn.mkdir, dir, 'p')
  local f = io.open(dir .. '/debug.log', 'a')
  if f then
    f:write(os.date('!%Y-%m-%dT%H:%M:%SZ') .. ' ' .. tostring(msg) .. '\n')
    f:close()
  end
end

--- Short texts for the policy's reason codes (Feature 007).
M.REASON_TEXT = {
  label_decision = 'the labeller sees a real decision',
  label_unknown = 'the labeller gave no valid label',
  labeller_error = 'the labeller failed',
  labeller_timeout = 'labeller timed out',
  feature_unknown = 'the feature is unknown',
  not_implementing = 'the feature is not in its implementation phase',
  no_next_task = 'tasks.md has no unchecked task',
  task_already_replied = 'the policy already replied for this task',
  consecutive_limit = 'too many automatic replies in a row',
  action_busy = 'another action was running',
  settings_invalid = 'the policy settings are invalid',
  audit_unwritable = 'the audit trail cannot be written',
  -- The judge (Feature 007 amendment, data model: Judge decision).
  judge_not_waiting = 'the judge found no question waiting',
  judge_error = 'the judge failed',
  judge_timeout = 'the judge timed out',
  judge_invalid = 'the judge gave an invalid answer',
  question_not_found = 'the question was not found on the screen',
  no_rule = 'no rule fits',
  developer_replied = 'you already replied in this turn',
  rule_unknown = 'the judge named an unknown rule',
  rule_disabled = 'the rule is turned off',
  plan_feature_unknown = 'the feature is unknown',
  plan_no_task = 'tasks.md has no unchecked task',
  -- Feature 018 (contracts/judge.md, Reason texts).
  plan_no_tasks_file = 'there is no tasks.md yet',
  plan_all_done = 'every task in tasks.md is done',
  input_not_empty = "there is unsent text in the agent's input box",
  judge_replied = 'the judge already replied in this turn',
  rule_being_saved = 'a rule is being saved for this question',
  mode_changed = 'the judge mode changed',
  rule_changed = 'the rule changed or was turned off',
}

function M.reason_text(code)
  return M.REASON_TEXT[code] or tostring(code)
end

local outcome_text_006 -- below

local function outcome_text(e)
  if e.head and e.head.type == 'decision' then
    if type(e.head.judge) == 'table' then
      local j = e.head.judge
      if j.outcome == 'proposed' then
        return 'proposed ' .. tostring(type(j.rule) == 'table' and j.rule.id or '?')
      end
      if j.outcome == 'not_waiting' or j.outcome == 'failed' then
        return 'not listed: ' .. M.reason_text(j.reason_code)
      end
      return 'asked: ' .. M.reason_text(j.reason_code)
    end
    local pol = type(e.head.policy) == 'table' and e.head.policy or {}
    if pol.outcome == 'proposed' then
      return 'proposed'
    end
    return 'asked: ' .. M.reason_text(pol.reason_code)
  end
  if e.head and e.head.type == 'rule' then
    return ''
  end
  local by = e.head and e.head.authorized_by
  local prefix = (by == 'policy' or by == 'judge') and 'auto · ' or ''
  return prefix .. outcome_text_006(e)
end

outcome_text_006 = function(e)
  if e.head and e.head.type == 'refused' then
    return 'refused: ' .. tostring(e.head.reason)
  end
  local last = e.outcome
  if not last then
    return 'outcome unknown'
  end
  if last.type == 'confirmed' then
    return 'confirmed'
  elseif last.type == 'not_confirmed' then
    return 'not confirmed'
  elseif last.type == 'send_failed' then
    if last.error == 'transport' or last.error == 'unknown_reply' then
      return 'outcome unknown: ' .. tostring(last.error)
    end
    return 'send failed: ' .. tostring(last.error)
  end
  return 'sent'
end

--- Every entry (records grouped by id), newest first, optionally filtered
--- by {project = path, feature = id, auto = true (Feature 007: automatic
--- replies only)}. Returns entries, unreadable lines.
function M.entries(filter)
  filter = filter or {}
  local dir = vim.fn.stdpath('state') .. '/specforge/audit'
  local by_id, list, unreadable = {}, {}, 0
  local names = {}
  if uv.fs_stat(dir) then
    for name, typ in vim.fs.dir(dir) do
      if typ == 'file' and name:match('%.jsonl$') then
        names[#names + 1] = name
      end
    end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local f = io.open(dir .. '/' .. name, 'rb')
    if f then
      for line in f:lines() do
        if line ~= '' then
          local ok, rec = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
          if not ok or type(rec) ~= 'table' or type(rec.id) ~= 'string' or type(rec.type) ~= 'string' then
            unreadable = unreadable + 1
          else
            local e = by_id[rec.id]
            if not e then
              e = { id = rec.id, records = {}, order = #list + 1 }
              by_id[rec.id] = e
              list[#list + 1] = e
            end
            e.records[#e.records + 1] = rec
            if rec.type == 'authorized' or rec.type == 'refused' or rec.type == 'decision' or rec.type == 'rule' then
              e.head = e.head or rec
            elseif OUTCOMES[rec.type] then
              e.outcome = rec
            end
          end
        end
      end
      f:close()
    end
  end
  local out = {}
  for _, e in ipairs(list) do
    if e.head then
      e.outcome_text = outcome_text(e)
      e.time = e.head.time or ''
      local keep = (not filter.project or e.head.project == filter.project)
        and (not filter.feature or e.head.feature == filter.feature)
        and (not filter.auto or (e.head.type == 'authorized'
          and (e.head.authorized_by == 'policy' or e.head.authorized_by == 'judge')))
      if keep then
        out[#out + 1] = e
      end
    end
  end
  table.sort(out, function(a, b)
    if a.time ~= b.time then
      return a.time > b.time
    end
    return a.order > b.order -- the same second: later in the file is newer
  end)
  return out, unreadable
end

---------------------------------------------------------------------------
-- The audit view (T022)
---------------------------------------------------------------------------

local V = { buf = nil, filter = {} }
M._view = V

local function one_line(s)
  s = tostring(s or ''):gsub('[%z\1-\31\127]', ' '):gsub('%s+', ' ')
  return vim.trim(s)
end

local function local_time(iso)
  local y, mo, d, h, mi, sec = tostring(iso):match('^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)Z$')
  if not y then
    return one_line(iso)
  end
  local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h),
    min = tonumber(mi), sec = tonumber(sec), isdst = false })
  -- os.time read the fields as local time; correct by the UTC offset.
  local utc = os.time(os.date('!*t', t))
  return os.date('%Y-%m-%d %H:%M', t + (t - utc))
end

local function project_label(path)
  return path and vim.fs.basename(path) or '(unregistered)'
end

local function filter_text(f)
  local t = 'all'
  if f.project then
    t = project_label(f.project) .. (f.feature and (' / ' .. f.feature) or '')
  end
  return t .. (f.auto and ' · auto only' or '')
end

local function short(s, n)
  s = one_line(s)
  if vim.fn.strchars(s) > n then
    return vim.fn.strcharpart(s, 0, n - 1) .. '…'
  end
  return s
end

--- Feature 007 amendment: a `rule` record's row.
local function rule_row(h)
  local r = h.action == 'delete' and h.before or h.after
  r = type(r) == 'table' and r or {}
  local done = ({ save = 'saved', edit = 'edited', enable = 'enabled', disable = 'disabled', delete = 'deleted' })[h.action]
    or one_line(h.action)
  return string.format('%s  rule · %s %s: "%s" → "%s"', local_time(h.time), one_line(r.id or '?'), done,
    short(r.kind, 60), short(r.reply, 60))
end

--- Dogfooding 019: the judge's reason of a turn it did not list, or nil.
--- The view shows it whole under the row, so the turn can be traced from
--- the audit view alone.
function M.unlisted_reason(e)
  local h = e.head
  local j = h and h.type == 'decision' and type(h.judge) == 'table' and h.judge or nil
  if j and (j.outcome == 'not_waiting' or j.outcome == 'failed') and type(j.reason) == 'string' and j.reason ~= '' then
    return one_line(j.reason)
  end
  return nil
end

--- An entry's row, and (Feature 019, FR-019, FR-020) its style marks
--- {col_start, col_end, group}: the question in the question style (no
--- band), the reply in SpecForgeReply, judge / policy / auto in
--- SpecForgeJudge, the outcome in SpecForgeOk or SpecForgeWarn, and the
--- rule a judge reply or decision used (`· S1 built-in`).
function M.row_text(e)
  local h = e.head
  if h.type == 'rule' then
    return rule_row(h), {}
  end
  local ui = require('specforge.ui')
  local agent = type(h.agent) == 'table' and h.agent or {}
  local ans = type(h.answer) == 'table' and h.answer or {}
  local answer = (ans.id and ans.kind == 'choice') and (tostring(ans.id) .. ' ' .. tostring(ans.value or ''))
    or tostring(ans.value or '')
  local waiting = h.item == 'waiting'
  local text, marks = waiting and '? ' or '', {}
  local function put(s, group)
    if group and #s > 0 then
      marks[#marks + 1] = { #text, #text + #s, group }
    end
    text = text .. s
  end
  put(local_time(h.time) .. '  ')
  local p_at = #text -- Review 1 B1: where the place starts
  put(string.format('%s / %s  %s  ', project_label(h.project),
    one_line(h.feature or 'feature unknown'), one_line(agent.name or '?')))
  local q_at = #text -- where the quoted part starts
  put('"')
  put(short(h.question, 40), ui.QUESTION)
  put('" → ')
  local rule
  local outcome = e.outcome_text or ''
  if waiting and h.type == 'decision' and type(h.judge) == 'table' then
    put('judge (' .. one_line(h.judge.mode or '?') .. ')', ui.JUDGE)
    rule = type(h.judge.rule) == 'table' and h.judge.rule or nil
    if h.judge.outcome == 'proposed' then
      outcome = 'proposed'
    end
  elseif waiting and h.type == 'decision' then
    local pol = type(h.policy) == 'table' and h.policy or {}
    put('policy (' .. one_line(pol.mode or '?') .. ')', ui.JUDGE)
  else
    put('"')
    put(short(answer, 40), ui.REPLY)
    put('"')
    if waiting and (h.authorized_by == 'judge' or h.authorized_by == 'policy') then
      rule = (type(h.judge) == 'table' and type(h.judge.rule) == 'table' and h.judge.rule)
        or (type(h.rule) == 'table' and h.rule) or nil
    end
  end
  local o_at = #text -- and where the outcome starts
  put('  ')
  local auto = outcome:match('^auto · ')
  if auto then
    put('auto', ui.JUDGE)
    put(' · ')
    outcome = outcome:sub(#auto + 1)
  end
  local og = nil
  if outcome == 'confirmed' then
    og = ui.OK
  elseif outcome == 'not confirmed' or outcome:match('^refused') or outcome:match('^send failed') then
    og = ui.WARN
  end
  put(outcome, og)
  if rule and rule.id then
    put(' · ')
    local id, rm = ui.rule_ref(one_line(rule.id), rule.list)
    marks[#marks + 1] = { #text, #text + #one_line(rule.id), ui.JUDGE }
    for _, m in ipairs(ui.cols(rm, #text)) do
      marks[#marks + 1] = m
    end
    put(id)
  end
  return text, marks, { p = p_at, q = q_at, o = o_at }
end

--- Review 1 B1: a row too wide for `width` in two lines, so the outcome and
--- the rule always show: the time, place, agent, outcome and rule first,
--- then the quoted question and reply, indented. Returns {line, marks}s.
function M.row_lines(e, width)
  local text, marks, at = M.row_text(e)
  local function cut(l)
    if vim.fn.strdisplaywidth(l) > width then
      return vim.fn.strcharpart(l, 0, math.max(1, width - 1)) .. '…'
    end
    return l
  end
  if vim.fn.strdisplaywidth(text) <= width then
    return { { text, marks } }
  end
  if not at then -- a rule row: cut at the width, as before (Review 2 R2-2)
    local l = cut(text)
    return { { l, vim.tbl_filter(function(m) return m[2] <= #l end, marks) } }
  end
  -- Line 1 keeps text[1, split] and the outcome; line 2 the rest, indented.
  -- The place moves down too when line 1 would still be cut.
  local indent = '    '
  local tail = text:sub(at.o + 1)
  local split = at.q
  if vim.fn.strdisplaywidth(vim.trim(text:sub(1, at.q)) .. tail) > width then
    split = at.p
  end
  local head = text:sub(1, split):gsub('%s+$', '')
  local l1, l2 = cut(head .. tail), cut(indent .. text:sub(split + 1, at.o))
  local m1, m2 = {}, {}
  for _, m in ipairs(marks) do
    if m[2] <= split then
      m1[#m1 + 1] = m
    elseif m[1] >= at.o then
      m1[#m1 + 1] = { m[1] - at.o + #head, m[2] - at.o + #head, m[3] }
    else
      m2[#m2 + 1] = { m[1] - split + #indent, m[2] - split + #indent, m[3] }
    end
  end
  return { { l1, m1 }, { l2, m2 } }
end

local function view_open()
  return V.buf ~= nil and vim.api.nvim_buf_is_valid(V.buf)
end

local function render()
  if not view_open() then
    return
  end
  local ui = require('specforge.ui')
  local entries, unreadable = M.entries(V.filter)
  local win = vim.fn.bufwinid(V.buf)
  local width = win ~= -1 and vim.api.nvim_win_get_width(win) or vim.o.columns
  local lines = {
    'Audit trail — filter: ' .. filter_text(V.filter) .. (unreadable > 0 and ('  · unreadable lines: ' .. unreadable) or ''),
  }
  local marks = {}
  local kl, km = ui.keys(ui.VIEW_KEYS.Audit, width)
  ui.shift(km, #lines, marks)
  vim.list_extend(lines, kl)
  if #entries == 0 then
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'No entries.'
  end
  -- Feature 019 (FR-001): one part per project, in the order the newest
  -- entry of each project comes; entries keep their order inside.
  local groups, order = {}, {}
  for _, e in ipairs(entries) do
    local key = e.head.project or false
    if not groups[key] then
      groups[key] = {}
      order[#order + 1] = key
    end
    table.insert(groups[key], e)
  end
  V.rows = {}
  for _, key in ipairs(order) do
    ui.section(lines, marks, key and project_label(key) or 'Outside registered projects', width)
    for _, e in ipairs(groups[key]) do
      for _, part in ipairs(M.row_lines(e, width)) do
        local l, rm = part[1], part[2]
        V.rows[#lines + 1] = e
        lines[#lines + 1] = l
        for _, m in ipairs(rm or {}) do
          if m[2] <= #l then
            marks[#marks + 1] = { line = #lines - 1, col_start = m[1], col_end = m[2], group = m[3] }
          end
        end
      end
      local why = M.unlisted_reason(e)
      if why then
        local label = '    judge: '
        for _, wl in ipairs(ui.wrap(why, width, label, string.rep(' ', #label))) do
          lines[#lines + 1] = wl
          marks[#marks + 1] = { line = #lines - 1, col_start = 0, col_end = #wl, group = ui.DIM }
        end
      end
    end
  end
  vim.bo[V.buf].modifiable = true
  vim.api.nvim_buf_set_lines(V.buf, 0, -1, false, lines)
  ui.apply(V.buf, marks)
  vim.bo[V.buf].modifiable = false
  vim.bo[V.buf].modified = false
end
M._render = render

--- The projects that have entries, sorted (nil = unregistered last).
local function projects_with_entries()
  local seen, out, unreg = {}, {}, false
  for _, e in ipairs((M.entries({}))) do
    local p = e.head.project
    if p == nil then
      unreg = true
    elseif not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end
  table.sort(out)
  return out, unreg
end

--- p: cycle the filter through the projects that have entries.
function M.next_project()
  local list = projects_with_entries()
  if #list == 0 then
    V.filter = {}
    return render()
  end
  local idx = 0
  for i, p in ipairs(list) do
    if p == V.filter.project then
      idx = i
    end
  end
  V.filter = { project = list[idx % #list + 1], auto = V.filter.auto }
  render()
end

function M.show_all()
  V.filter = {}
  render()
end

--- m on a reply row of a waiting item (Feature 007 amendment): save a
--- rule with its question and the reply that was sent.
function M.learn_at_cursor(on_done)
  local win = view_open() and vim.fn.bufwinid(V.buf) or -1
  local e = win ~= -1 and (V.rows or {})[vim.api.nvim_win_get_cursor(win)[1]] or nil
  local h = e and e.head
  if not h or h.item ~= 'waiting' or h.type ~= 'authorized' or type(h.answer) ~= 'table' then
    vim.notify('SpecForge: on a reply to a waiting agent: ' .. require('specforge.ui').hint_text({ { 'm', 'rule' } }),
      vim.log.levels.INFO)
    return on_done and on_done(nil)
  end
  local main = h.project
  local repos = package.loaded['specforge.dashboard'] and package.loaded['specforge.dashboard']._state.repos or {}
  if main and type(repos[main]) == 'table' and repos[main].main_checkout then
    main = repos[main].main_checkout
  end
  require('specforge.rules').learn(main, { question = h.question, reply = h.answer.value }, on_done)
end

--- A: toggle "automatic replies only" (Feature 007).
function M.toggle_auto()
  V.filter.auto = not V.filter.auto or nil
  render()
end

function M.close_view()
  if view_open() then
    pcall(vim.api.nvim_buf_delete, V.buf, { force = true })
  end
  V.buf = nil
end

--- Open the audit view below `anchor_win` (the dashboard window), or reuse
--- it. filter = {project?, feature?}.
function M.open_view(filter, anchor_win)
  V.filter = filter or {}
  if view_open() then
    local win = vim.fn.bufwinid(V.buf)
    if win == -1 then
      win = vim.api.nvim_open_win(V.buf, true, { split = 'below', win = anchor_win or -1 })
      vim.w[win].specforge_aux = true
      require('specforge.ui').view_window(win)
    end
    vim.api.nvim_set_current_win(win)
    render()
    return V.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://audit')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('p', M.next_project, 'Filter by the next project')
  map('a', M.show_all, 'Show all entries')
  map('A', M.toggle_auto, 'Show only automatic replies, or all again')
  map('m', function() M.learn_at_cursor() end, 'Save a reply rule from this reply')
  map('q', M.close_view, 'Close the audit view')
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      if V.buf == buf then
        V.buf = nil
      end
    end,
  })
  V.buf = buf
  local win = vim.api.nvim_open_win(buf, true, { split = 'below', win = anchor_win or -1 })
  vim.w[win].specforge_aux = true
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', list = false }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = win })
  end
  require('specforge.ui').view_window(win)
  require('specforge.ui').on_resize(buf, render) -- Feature 019 (R6)
  render()
  return buf
end

return M
