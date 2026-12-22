-- A second SpecForge Neovim for tests/readable.lua (Feature 019, U17–U20):
-- it shares the test's isolated state folder and fake Herdr server (both
-- through the environment), takes the judge locks it is given and then runs
-- the Lua files the test drops into SF_CMD (1.lua, 2.lua, …) in order. The
-- judge is tests/fixtures/fake_judge.lua; nothing real is reached.
--   SF_ROOT  the repository     SF_CFG  vim.g.specforge as JSON
--   SF_CMD   the command folder SF_READY written once the locks are taken
--   SF_TAKE  project paths whose judge lock to take, separated by newlines
local uv = vim.uv
local ROOT = vim.env.SF_ROOT
vim.opt.runtimepath:prepend(ROOT)
package.path = ROOT .. '/?.lua;' .. package.path
local f = assert(io.open(vim.env.SF_CFG, 'rb'))
vim.g.specforge = vim.json.decode(f:read('*a'))
f:close()
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.columns, vim.o.lines = 160, 50

FJ = require('tests.fixtures.fake_judge') -- global: the command files script it
local judgelock = require('specforge.judgelock')
for p in (vim.env.SF_TAKE or ''):gmatch('[^\n]+') do
  assert(judgelock.acquire(p), 'lock taken: ' .. p)
end
local done
require('specforge.dashboard').open(function()
  done = true
end)
vim.wait(5000, function()
  return done
end, 10)
local r = assert(io.open(vim.env.SF_READY, 'wb'))
r:write(tostring(uv.os_getpid()))
r:close()

local n = 0
while true do
  vim.wait(30)
  local next_file = vim.env.SF_CMD .. '/' .. (n + 1) .. '.lua'
  if uv.fs_stat(next_file) then
    n = n + 1
    dofile(next_file)
  end
end
