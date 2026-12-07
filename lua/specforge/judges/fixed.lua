-- Fixed judge (Feature 007 amendment, specs/007-waiting-agents/contracts/
-- judge.md#fixed). Pure Lua and synchronous, no provider, English patterns,
-- best-effort: the agent kind's adapter reads the question (the first
-- version's reading), and the first version's continue keywords point at
-- the starter rule S1 when it is enabled. Anything else names no rule, so
-- the developer is asked.
local M = { name = 'fixed' }

-- Words that make a question a real decision: a destructive step or one
-- outside the plan.
M.DESTRUCTIVE = { 'delete', 'remove', 'drop', 'reset', 'force', 'overwrite', 'push', 'deploy', 'release',
  'migrate', 'production', 'credential', 'secret' }
M.CONTINUE = { 'should i continue', 'should i proceed', 'should i go on', 'should i move on', 'should i go ahead',
  'should i start with', 'shall i', 'do you want me to continue', 'do you want me to proceed', 'ready to proceed',
  'next task', 'next phase' }
M.STARTER = 'S1'

local function word(s, w)
  return s:find('%f[%a]' .. w .. '%f[%A]') ~= nil
end

--- The first decision marker in a lower-cased question, and its kind.
local function decision_marker(q)
  if q:find(' or ', 1, true) then
    return 'or', 'a choice'
  end
  for _, w in ipairs({ 'which', 'prefer', 'option' }) do
    if word(q, w) then
      return w, 'a choice'
    end
  end
  for line in q:gmatch('[^\n]+') do
    if line:match('^%s*%d+[%.%)]') or line:match('^%s*%a[%.%)]%s') then
      return 'a list', 'a choice'
    end
  end
  local _, n = q:gsub('%?', '')
  if n > 1 then
    return 'more than one ?', 'a choice'
  end
  for _, w in ipairs(M.DESTRUCTIVE) do
    if word(q, w) then
      return w, 'destructive or out-of-plan'
    end
  end
end

local function cut(s, n)
  local chars = {}
  for ch in s:gmatch('[%z\1-\127\192-\253][\128-\191]*') do
    if #chars >= n then
      break
    end
    chars[#chars + 1] = ch
  end
  return table.concat(chars)
end

function M.judge(input, cb)
  local parse = type(input.adapter_parse) == 'table' and input.adapter_parse or {}
  local question = type(parse.question) == 'string' and parse.question or ''
  if not parse.waiting or question == '' then
    cb({ waiting = false, reason = 'the adapter read no question' })
    return nil
  end
  local kind = cut(vim.split(question, '\n', { plain = true })[1], 200)
  local q = question:lower()
  local marker, why = decision_marker(q)
  if marker then
    cb({ waiting = true, question = question, reason = 'contains "' .. marker .. '": ' .. why, kind = kind })
    return nil
  end
  local has_starter = false
  for _, r in ipairs(input.rules or {}) do
    has_starter = has_starter or r.id == M.STARTER
  end
  for _, p in ipairs(M.CONTINUE) do
    if q:find(p, 1, true) then
      if has_starter then
        cb({ waiting = true, question = question, rule = M.STARTER,
          reason = 'asks to continue ("' .. p .. '"); no choice or destructive word', kind = kind })
      else
        cb({ waiting = true, question = question, reason = 'asks to continue, but ' .. M.STARTER .. ' is off',
          kind = kind })
      end
      return nil
    end
  end
  cb({ waiting = true, question = question, reason = 'no continue pattern', kind = kind })
  return nil
end

return M
