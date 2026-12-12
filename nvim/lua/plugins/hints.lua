-- which-key: popup with the next keys while typing a prefix.
--
-- Descriptions of individual mappings come from their `desc` fields in
-- lua/keymap.lua and lua/navigation.lua; only the group labels
-- for multi-key prefixes are declared here.
local M = {}

local groups = {
	{ "<leader>a", group = "ai", mode = { "n", "v" } },
	{ "<leader>b", group = "buffers" },
	{ "<leader>f", group = "find" },
	{ "<leader>fq", group = "lists" },
	{ "<leader>g", group = "git" },
	{ "<leader>h", group = "git hunks" },
	{ "<leader>l", group = "lsp" },
	{ "<leader>ls", group = "server" },
	{ "<leader>p", group = "paths" },
	{ "<leader>r", group = "config" },
	{ "<leader>s", group = "splits" },
	{ "<leader>t", group = "tabs" },
}

function M.setup()
	local ok, wk = pcall(require, "which-key")
	if not ok then
		vim.notify("which-key: " .. tostring(wk), vim.log.levels.WARN)
		return
	end

	wk.setup({
		preset = "modern",
		-- Auto triggers cover every mode by default, operator-pending ("o")
		-- included. There they open the popup with motion hints as soon as
		-- d/y/c is pressed and the motion is not typed yet, which reads as
		-- lag in normal editing. Hints stay on <Leader>, g, z and <C-w>.
		triggers = { { "<auto>", mode = "nixs" } },
	})
	wk.add(groups)

	vim.keymap.set("n", "<leader>?", function()
		wk.show({ global = false })
	end, { desc = "Buffer-local keymaps" })
end

return M
