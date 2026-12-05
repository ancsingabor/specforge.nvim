-- Line adapter preset (Feature 006, contracts/adapter.md). Vendor-neutral
-- and opt-in: for an agent that prints a question and then reads one line.
-- The last non-empty screen line is the input line. It must end with an
-- input marker (>, :, ?, or a bracket with a slash such as [y/n]); a line that is only a marker takes its
-- question from up to 3 non-empty lines above it. [y/n], (y/N) and
-- (yes/no) in the question give the choices yes and no. Pure Lua, no I/O.
-- Feature 007: waiting agents are read and answered as by the generic
-- preset.
local M = { name = 'line' }

local function rtrim(s)
  return (s:gsub('%s+$', ''))
end

local function not_understood()
  return { understood = false, question = '', choices = {}, free_text = false }
end

function M.read(screen)
  local last
  for i = #screen, 1, -1 do
    if vim.trim(screen[i]) ~= '' then
      last = i
      break
    end
  end
  if not last then
    return not_understood()
  end
  local input = vim.trim(screen[last])
  local bracket = input:match('(%b[])$') or input:match('(%b())$')
  if not input:match('[>:%?]$') and not (bracket and bracket:find('/', 1, true)) then
    return not_understood()
  end
  local question
  if input:match('^[>:%?]$') then
    local above = {}
    for i = last - 1, 1, -1 do
      local l = rtrim(screen[i])
      if vim.trim(l) == '' or #above == 3 then
        break
      end
      table.insert(above, 1, vim.trim(l))
    end
    question = table.concat(above, '\n')
  else
    question = vim.trim((input:gsub('%s*>$', '')))
  end
  if question == '' then
    return not_understood()
  end
  local choices = {}
  local low = question:lower()
  if low:find('[y/n]', 1, true) or low:find('(y/n)', 1, true) or low:find('(yes/no)', 1, true) then
    choices = { { label = 'yes', id = 'y' }, { label = 'no', id = 'n' } }
  end
  return { understood = true, question = question, choices = choices, free_text = { multiline = false } }
end

function M.deliver(_, answer)
  if answer.kind == 'choice' then
    return { { text = answer.id, keys = { 'Enter' } } }
  end
  return { { text = answer.text, keys = { 'Enter' } } }
end

-- Feature 007 (contracts/adapter.md): as the generic preset.
function M.read_waiting(screen)
  return require('specforge.adapters.generic').read_waiting(screen)
end

function M.deliver_reply(wparse, text)
  return require('specforge.adapters.generic').deliver_reply(wparse, text)
end

return M
