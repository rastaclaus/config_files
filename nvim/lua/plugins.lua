vim.pack.add({
	{ src = "https://github.com/stevearc/conform.nvim" }, -- formatting
	{ src = "https://github.com/neovim/nvim-lspconfig" }, -- server configs for vim.lsp
	{ src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" }, -- parsers + queries
})

require("plugins.treesitter")
require("plugins.conform")
