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
