if vim.pack then
    vim.pack.add{
        {src = 'https://github.com/morhetz/gruvbox'},
        {src = 'https://github.com/nvim-treesitter/nvim-treesitter', lazy = false, build = ':TSUpdate'},
        {src = 'https://github.com/lervag/vimtex'},
        {src = 'https://github.com/RRethy/vim-hexokinase'}
    }
else
    -- Debian 13 ships Neovim 0.10.4; vim.pack was added in Neovim 0.12.
    vim.notify_once(
        'Neovim 0.12+ is required for vim.pack plugins; continuing without plugins.',
        vim.log.levels.WARN
    )
end
