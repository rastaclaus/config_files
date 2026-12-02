-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
local project = require("project")

---@type vim.lsp.Config
return {
	cmd = { "ruff", "server" },
	filetypes = { "python" },
	root_markers = project.python_root_markers,
}
