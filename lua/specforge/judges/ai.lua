-- AI judge (Feature 007 amendment, specs/007-waiting-agents/contracts/
-- judge.md#ai, research R15). Asks the configured model provider through
-- Feature 002's boundary (specforge.provider) with the `judge` schema. The
-- prompt holds only the masked screen, the enabled rules' kinds (never
-- their replies) and the facts, each in an untrusted-data block. The
-- result can name a rule, but never writes the text that is sent.
local provider = require('specforge.provider')

local M = { name = 'ai' }

function M.judge(input, cb)
  -- provider.run calls back with (result, error).
  return provider.run('judge', provider.judge_prompt(input), function(res, err)
    if err or res == nil then
      return cb(nil, err or 'no result')
    end
    cb(res)
  end, { project = input.project })
end

return M
