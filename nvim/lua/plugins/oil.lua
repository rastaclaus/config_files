local oil = require("oil")
local detail = false

oil.setup({
	-- Две sign-колонки нужны oil-git-status: индекс и рабочее дерево.
	win_options = {
		signcolumn = "yes:2",
	},
	keymaps = {
		gd = {
			desc = "Toggle file detail view",
			callback = function()
				detail = not detail
				oil.set_columns(detail and { "icon", "permissions", "size", "mtime" } or { "icon" })
			end,
		},
	},
})
require("oil-git-status").setup({
	show_ignored = true,
})
vim.g.loaded_nvim_dir_plugin = true
vim.keymap.set("n", "<leader>e", "<Cmd>Oil<CR>", { desc = "Open file explorer" })
