-- nvim-autopairs: closing pairs while typing.
--
-- Setup costs ~2 ms. It maps <CR> globally (and leaves it alone while the
-- completion popup is open) plus <BS> and one insert-mode map per opening
-- character in every buffer. Laziness buys nothing, because the first
-- keystroke in insert mode must already pair.
local M = {}

function M.setup()
	local ok, autopairs = pcall(require, "nvim-autopairs")
	if not ok then
		vim.notify("nvim-autopairs: " .. tostring(autopairs), vim.log.levels.WARN)
		return
	end

	autopairs.setup({
		-- The option replaces the built-in list instead of extending it, so the
		-- upstream defaults are repeated here. "fzf" is the fzf-lua prompt: it
		-- lives in a terminal buffer, an explicit entry keeps it skipped.
		disable_filetype = { "TelescopePrompt", "spectre_panel", "snacks_picker_input", "fzf" },
		-- <M-e> in insert mode wraps the text before the cursor: press it, move
		-- to the desired opening position and type the pair character.
		fast_wrap = { map = "<M-e>" },
	})
end

return M
