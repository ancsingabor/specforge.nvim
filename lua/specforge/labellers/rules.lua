-- Rule-based labeller (Feature 007, specs/007-waiting-agents/contracts/
-- labeller.md). Pure Lua and synchronous, English patterns, best-effort
-- (FR-009). It only proposes a label; the continue policy decides, and the
-- only text it can ever send is the developer's fixed reply.
local M = { name = 'rules' }

-- Words that make a question a real decision: a destructive step or one
-- outside the plan.
M.DESTRUCTIVE = { 'delete', 'remove', 'drop', 'reset', 'force', 'overwrite', 'push', 'deploy', 'release',
  'migrate', 'production', 'credential', 'secret' }
M.CONTINUE = { 'should i continue', 'should i proceed', 'should i go on', 'should i move on', 'should i go ahead',
  'should i start with', 'shall i', 'do you want me to continue', 'do you want me to proceed', 'ready to proceed',
  'next task', 'next phase' }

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

function M.label(input, cb)
  local q = tostring(input and input.question or ''):lower()
  local marker, kind = decision_marker(q)
  if marker then
    cb({ label = 'real_decision', reason = 'contains "' .. marker .. '": ' .. kind })
    return nil
  end
  for _, p in ipairs(M.CONTINUE) do
    if q:find(p, 1, true) then
      cb({ label = 'continuation', reason = 'asks to continue; no choice or destructive word' })
      return nil
    end
  end
  cb({ label = 'real_decision', reason = 'no continue pattern' })
  return nil
end

return M
