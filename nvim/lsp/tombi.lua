-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
---@type vim.lsp.Config
return {
	cmd = { "tombi", "lsp" },
	filetypes = { "toml" },
	root_markers = { "tombi.toml", "pyproject.toml", ".git" },
}
