-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
---@type vim.lsp.Config
return {
	cmd = { "docker-langserver", "--stdio" },
	filetypes = { "dockerfile" },
	root_markers = { "Dockerfile" },
}
