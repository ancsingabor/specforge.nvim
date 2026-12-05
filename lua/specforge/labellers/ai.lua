-- AI labeller (Feature 007, specs/007-waiting-agents/contracts/labeller.md,
-- research R7). Asks the configured model provider through Feature 002's
-- boundary (specforge.provider) with the `label` schema. The prompt holds
-- only the masked question and next task, each in an untrusted-data block.
-- The result is a label and a reason; it can never change what is sent.
local provider = require('specforge.provider')

local M = { name = 'ai' }

function M.label(input, cb)
  -- provider.run calls back with (result, error).
  return provider.run('label', provider.label_prompt(input.question, input.next_task), function(res, err)
    if err or res == nil then
      return cb(nil, err or 'no result')
    end
    cb(res)
  end)
end

return M
