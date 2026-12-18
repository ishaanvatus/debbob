local ok, treesitter = pcall(require, 'nvim-treesitter')
if not ok then
  return
end

treesitter.setup {
  -- Directory to install parsers and queries to (prepended to `runtimepath` to have priority)
  install_dir = vim.fn.stdpath('data') .. '/site'
}
local langs = { 'c', 'lua', 'python', 'bash' }

treesitter.install(langs)

vim.api.nvim_create_autocmd('FileType', {
  pattern = langs,
  callback = function() vim.treesitter.start() end,
})
