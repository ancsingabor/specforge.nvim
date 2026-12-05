-- Scripted labeller for tests/waiting.lua (specs/007-waiting-agents/
-- contracts/labeller.md). It never contacts a model. M.script is a list of
-- rules {match, result, raise, err, delay_ms, never}; the first rule whose
-- plain `match` appears in the question applies. Every input is kept in
-- M.calls; every cancel() of a handle counts in M.cancelled.
local M = { name = 'fake', calls = {}, script = {}, cancelled = 0 }

function M.reset()
  M.calls, M.script, M.cancelled = {}, {}, 0
end

function M.label(input, cb)
  M.calls[#M.calls + 1] = input
  local rule
  for _, r in ipairs(M.script) do
    if (input.question or ''):find(r.match, 1, true) then
      rule = r
      break
    end
  end
  rule = rule or { result = { label = 'real_decision', reason = 'fake default' } }
  if rule.raise then
    error(rule.raise)
  end
  if rule.err then
    cb(nil, rule.err)
  elseif not rule.never then
    if rule.delay_ms then
      vim.defer_fn(function()
        cb(rule.result)
      end, rule.delay_ms)
    else
      cb(rule.result)
    end
  end
  return {
    cancel = function()
      M.cancelled = M.cancelled + 1
    end,
  }
end

return M
