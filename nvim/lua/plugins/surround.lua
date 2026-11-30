-- nvim-surround: add, delete and change surrounding pairs.
--
-- ys{motion}{char} surrounds a motion, cs{old}{new} changes a pair, ds{char}
-- deletes it, and S/gS surround a visual selection. The plugin installs its own
-- mappings with `desc`, so which-key labels them without declarations here.
local M = {}

function M.setup()
	local ok, surround = pcall(require, "nvim-surround")
	if not ok then
		vim.notify("nvim-surround: " .. tostring(surround), vim.log.levels.WARN)
		return
	end

	surround.setup({
		-- Flash the affected region, matching the yank highlight in
		-- lua/autocmd.lua instead of the default silent 0 ms.
		highlight = { duration = 120 },
	})
end

return M
