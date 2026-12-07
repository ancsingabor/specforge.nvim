-- Generic adapter preset (Feature 006, contracts/adapter.md): understands
-- no blocked prompt and sends nothing to one. Used for every agent kind with
-- no adapter, and whenever an adapter fails. The core shows Herdr's own
-- status text, when there is one, as the question.
-- Feature 007 (specs/007-waiting-agents/contracts/adapter.md) adds the
-- waiting functions, which work for any agent: a finished turn is waiting
-- when one of the last lines ends in "?". Best-effort (FR-003). Pure Lua,
-- no I/O.
local M = { name = 'generic' }

M.LAST_LINES = 6 -- the question must be among this many last lines
M.ABOVE = 2 -- lines of the question's paragraph kept above it

function M.read(_)
  return { understood = false, question = '', choices = {}, free_text = false }
end

function M.deliver(_, _)
  return nil, 'not supported'
end

-- Characters a rule or a box border is drawn with.
local RULE = { '─', '━', '│', '┃', '╭', '╮', '╰', '╯', '┌', '┐', '└', '┘', '├', '┤', '=', '-', '_', ' ' }
local PROMPTS = { ['>'] = true, ['❯'] = true, ['›'] = true, ['$'] = true, ['%'] = true, ['#'] = true }

local function is_rule(s)
  if s == '' then
    return false
  end
  for _, ch in ipairs(RULE) do
    s = s:gsub(vim.pesc(ch), '')
  end
  return s == ''
end

--- Whether a line ends in "?" once trailing quotes and brackets are gone.
function M.asks(s)
  s = vim.trim(s):gsub('["\'%)%]]+$', '')
  return s:sub(-1) == '?'
end

--- The visible lines left for reading: rules, box borders, bare prompt
--- markers and trailing blank lines dropped. Blank lines inside stay, so
--- paragraphs can be told apart.
local function kept_lines(screen)
  local out = {}
  for _, raw in ipairs(screen) do
    -- A box's side borders, as around an input box.
    local s = vim.trim(raw)
    for _, side in ipairs({ '│', '┃' }) do
      if s:sub(1, #side) == side then
        s = s:sub(#side + 1)
      end
      if #s >= #side and s:sub(-#side) == side then
        s = s:sub(1, -#side - 1)
      end
    end
    s = vim.trim(s)
    if not is_rule(s) and not PROMPTS[s] then
      out[#out + 1] = s
    end
  end
  while #out > 0 and out[#out] == '' do
    table.remove(out)
  end
  return out
end

function M.read_waiting(screen)
  local lines = kept_lines(screen)
  local seen, hit = 0, nil
  for i = #lines, 1, -1 do
    if lines[i] ~= '' then
      seen = seen + 1
      if M.asks(lines[i]) then
        hit = i
        break
      end
      if seen == M.LAST_LINES then
        break
      end
    end
  end
  if not hit then
    return { waiting = false, question = '' }
  end
  -- A numbered choice menu with its cursor below the question is a blocked
  -- prompt (006), never waiting.
  for i = hit + 1, #lines do
    if lines[i]:match('^>%s*%d+[%.%)]') or lines[i]:match('^❯%s*%d+[%.%)]') then
      return { waiting = false, question = '' }
    end
  end
  local q = { lines[hit] }
  for i = hit - 1, math.max(1, hit - M.ABOVE), -1 do
    if lines[i] == '' then
      break
    end
    table.insert(q, 1, lines[i])
  end
  return { waiting = true, question = table.concat(q, '\n') }
end

function M.deliver_reply(_, text)
  return { { text = text, keys = { 'Enter' } } }
end

return M
