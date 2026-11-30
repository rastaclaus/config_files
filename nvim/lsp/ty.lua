-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
---@type vim.lsp.Config
return {
	cmd = { "ty", "server" },
	filetypes = { "python" },
	root_markers = {
		"ty.toml",
		"pyproject.toml",
		"setup.py",
		"setup.cfg",
		"requirements.txt",
		"Pipfile",
		"ruff.toml",
		".git",
	},
	-- `settings.ty` is the payload Neovim serves for ty's
	-- `workspace/configuration` request (section "ty"). Unlike Helix, Neovim does
	-- not reuse it as `initializationOptions`, so the `ty` wrapper is correct here.
	settings = {
		ty = {
			diagnosticMode = "workspace",
			completions = {
				autoImport = true,
			},
		},
	},
}
