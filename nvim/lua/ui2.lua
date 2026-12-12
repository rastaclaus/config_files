-- Experimental core UI (Neovim 0.13, |ui2|): messages, cmdline and dialogs move
-- out of the legacy message grid into their own windows. No more "Press ENTER"
-- prompts, the cmdline is highlighted while typing, :messages opens a real
-- buffer. Set NVIM_NO_UI2=1 to get the classic grid back.
if vim.env.NVIM_NO_UI2 then
	return { enabled = false }
end

local ok, ui2 = pcall(require, "vim._core.ui2")
if not ok then
	vim.notify("ui2: " .. tostring(ui2), vim.log.levels.DEBUG)
	return { enabled = false }
end

-- Everything that used to be a message-grid line goes to the cmdline window, the
-- default target, so the layout looks the same as before.
ui2.enable({ enable = true })

-- Draw the command line only when needed. The statusline shows the mode.
vim.o.cmdheight = 0

-- ui2 anchors the cmdline window one row below the last statusline. With
-- 'cmdheight'=0 that row is the statusline itself, so `:` made the file name and
-- position disappear while typing. Anchor the window just above the statusline
-- instead: only the last buffer line is covered, the statusline stays.
local group = vim.api.nvim_create_augroup("ui2_cmdline", { clear = true })
local cmd_win = -1

local function pin_cmdline()
	if vim.o.cmdheight ~= 0 then
		return -- the cmdline has its own row below the statusline
	end
	local laststatus = vim.o.laststatus
	if laststatus == 0 or (laststatus == 1 and #vim.api.nvim_tabpage_list_wins(0) == 1) then
		return -- no statusline to keep visible
	end
	if not (cmd_win > 0 and vim.api.nvim_win_is_valid(cmd_win)) then
		return
	end
	if vim.api.nvim_win_get_config(cmd_win).relative ~= "laststatus" then
		return -- ui2 changed its layout, leave it alone
	end
	-- The SW corner sits on the top row of the last statusline, so a 1-line
	-- cmdline (and a growing prompt or message) extends upwards from there.
	local ok, err = pcall(vim.api.nvim_win_set_config, cmd_win, {
		relative = "laststatus",
		row = 0,
		col = 0,
		anchor = "SW",
	})
	if not ok then
		vim.notify("ui2 cmdline: " .. tostring(err), vim.log.levels.DEBUG)
	end
end

-- FileType fires when ui2 creates (or recreates) the window, with it current.
vim.api.nvim_create_autocmd("FileType", {
	group = group,
	pattern = "cmd",
	callback = function()
		cmd_win = vim.api.nvim_get_current_win()
		pin_cmdline()
	end,
})

-- A message drawn in the cmdline window resets its position, so re-pin before
-- the next cmdline is shown.
vim.api.nvim_create_autocmd("CmdlineEnter", { group = group, callback = pin_cmdline })

return { enabled = true }
