-- Scripted judge for tests/waiting.lua (specs/007-waiting-agents/
-- contracts/judge.md). It never contacts a model. M.script is a list of
-- rules {match, result, raise, err, delay_ms, never}; the first rule whose
-- plain `match` appears in the screen applies. Every input is kept in
-- M.calls; every cancel() of a handle counts in M.cancelled.
local M = { name = 'fake', calls = {}, script = {}, cancelled = 0 }

function M.reset()
  M.calls, M.script, M.cancelled = {}, {}, 0
end

--- The default: the last screen line ending in "?" is the question.
local function default(input)
  for i = #input.screen, 1, -1 do
    local l = vim.trim(input.screen[i])
    if l:sub(-1) == '?' then
      return { waiting = true, question = l, rule = nil, reason = 'fake default', kind = 'fake kind' }
    end
  end
  return { waiting = false, reason = 'fake default' }
end

function M.judge(input, cb)
  M.calls[#M.calls + 1] = input
  local text = table.concat(input.screen or {}, '\n')
  local rule
  for _, r in ipairs(M.script) do
    if text:find(r.match, 1, true) then
      rule = r
      break
    end
  end
  rule = rule or { result = default(input) }
  if rule.raise then
    error(rule.raise)
  end
  if rule.err then
    cb(nil, rule.err)
  elseif not rule.never then
    local result = rule.result
    if type(result) == 'function' then
      result = result(input)
    end
    if rule.delay_ms then
      vim.defer_fn(function()
        cb(result)
      end, rule.delay_ms)
    else
      cb(result)
    end
  end
  return {
    cancel = function()
      M.cancelled = M.cancelled + 1
    end,
  }
end

return M
