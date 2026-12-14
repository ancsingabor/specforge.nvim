-- SpecForge entry point. Feature code loads only when the command runs.
if vim.g.loaded_specforge then
  return
end
vim.g.loaded_specforge = true

vim.api.nvim_create_user_command('SpecForge', function()
  require('specforge.dashboard').open()
end, { nargs = 0, desc = 'Open the SpecForge project dashboard' })

vim.api.nvim_create_user_command('SpecForgeVocabulary', function()
  require('specforge.vocabulary').open()
end, { nargs = 0, desc = 'Open the SpecForge vocabulary list' })

-- Feature 013: the tokens of SpecForge's own model calls.
vim.api.nvim_create_user_command('SpecForgeUsage', function()
  require('specforge.usage').open()
end, { nargs = 0, desc = 'Show the tokens SpecForge itself used' })

-- Feature 007 (research R5): watch for waiting and blocked agents while the
-- dashboard is closed. The watcher checks vim.g.specforge.watch and the
-- registry itself; it loads 2 s after start-up. A plugin manager may load
-- this file after VimEnter (lazy loading, dogfooding finding D1): then it
-- starts 2 s after loading.
local group = vim.api.nvim_create_augroup('specforge_watch', { clear = true })
local function start_watch_later()
  vim.defer_fn(function()
    pcall(function()
      require('specforge.watch').start()
    end)
  end, 2000)
end
if vim.v.vim_did_enter == 1 then
  start_watch_later()
else
  vim.api.nvim_create_autocmd('VimEnter', { group = group, once = true, callback = start_watch_later })
end
vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    local watch = package.loaded['specforge.watch']
    if watch then
      pcall(watch.stop)
    end
  end,
})

-- Feature 008: SpecForge's named styles, defined before any view opens.
pcall(function()
  require('specforge.ui').setup()
end)
