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
return { enabled = true }
