-- Generic adapter preset (Feature 006, contracts/adapter.md): understands
-- nothing and sends nothing. Used for every agent kind with no adapter, and
-- whenever an adapter fails. The core shows Herdr's own status text, when
-- there is one, as the question.
local M = { name = 'generic' }

function M.read(_)
  return { understood = false, question = '', choices = {}, free_text = false }
end

function M.deliver(_, _)
  return nil, 'not supported'
end

return M
