-- Basic autocommands
local augroup = vim.api.nvim_create_augroup("UserConfig", {})

-- Big files: skip treesitter and expr folds above 1.5 MB, and also disable
-- syntax, LSP, undo and spell above 10 MB. Prevents hangs on minified bundles,
-- logs and generated JSON.
local BIGFILE_HIGHLIGHT = 1.5 * 1024 * 1024
local BIGFILE_FULL = 10 * 1024 * 1024
local bigfile_options = {}

vim.api.nvim_create_autocmd("BufReadPre", {
	group = augroup,
	callback = function(args)
		local buf = args.buf
		local size = vim.fn.getfsize(args.file)
		vim.b[buf].bigfile = size >= BIGFILE_HIGHLIGHT or nil
		vim.b[buf].bigfile_full = size >= BIGFILE_FULL or nil
		local saved = bigfile_options[buf]
		if vim.b[buf].bigfile_full then
			saved = saved or { windows = {} }
			bigfile_options[buf] = saved
			if saved.undofile == nil then
				saved.undofile = vim.bo[buf].undofile
			end
			vim.bo[buf].undofile = false
		elseif saved and saved.undofile ~= nil then
			-- Set this before Neovim reads persistent undo for the new contents.
			vim.bo[buf].undofile = saved.undofile
			saved.undofile = nil
		end
	end,
})

local function apply_bigfile_options(args)
	local buf = args.buf
	local big = vim.b[buf].bigfile
	local full = vim.b[buf].bigfile_full
	local saved = bigfile_options[buf]
	if not big and not saved then
		return
	end
	saved = saved or { windows = {} }
	bigfile_options[buf] = saved
	if big then
		-- Runtime ftplugins can start Tree-sitter despite our FileType guard.
		pcall(vim.treesitter.stop, buf)
	end
	local bo = vim.bo[buf]
	if full and bo.syntax ~= "" then
		saved.syntax = bo.syntax
		bo.syntax = ""
	elseif not full and saved.syntax then
		if bo.syntax == "" and not vim.treesitter.highlighter.active[buf] then
			bo.syntax = saved.syntax
		end
		saved.syntax = nil
	end
	for _, win in ipairs(vim.fn.win_findbuf(buf)) do
		local wo = vim.wo[win][0]
		local original = saved.windows[win] or {}
		local function override(option, value, active)
			if active then
				if original[option] == nil then
					original[option] = wo[option]
				end
				if wo[option] ~= value then
					wo[option] = value
				end
			elseif original[option] ~= nil then
				if wo[option] == value then
					wo[option] = original[option]
				end
				original[option] = nil
			end
		end
		override("foldmethod", "manual", big)
		override("spell", false, full)
		override("list", false, full)
		saved.windows[win] = next(original) and original or nil
	end
	if not big and not next(saved.windows) then
		bigfile_options[buf] = nil
	end
end

vim.api.nvim_create_autocmd({ "FileType", "BufReadPost", "BufWinEnter" }, {
	group = augroup,
	callback = apply_bigfile_options,
})

-- Splits copy local options and don't necessarily fire BufWinEnter. Copy
-- their originals too, so the new window recovers when the file shrinks.
local previous_win
vim.api.nvim_create_autocmd("WinLeave", {
	group = augroup,
	callback = function()
		previous_win = vim.api.nvim_get_current_win()
	end,
})
vim.api.nvim_create_autocmd("WinNew", {
	group = augroup,
	callback = function(args)
		local saved = bigfile_options[args.buf]
		local original = saved and saved.windows[previous_win]
		local win = vim.api.nvim_get_current_win()
		if original and win ~= previous_win then
			saved.windows[win] = vim.deepcopy(original)
		end
	end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
	group = augroup,
	callback = function(args)
		bigfile_options[args.buf] = nil
	end,
})

-- Highlight yanked/put text (brief flash, no lingering)
local hl_op = { higroup = "IncSearch", timeout = 120, priority = vim.hl.priorities.user }
vim.api.nvim_create_autocmd({ "TextYankPost", "TextPutPost" }, {
	group = augroup,
	callback = function()
		vim.hl.hl_op(hl_op)
	end,
})

-- Return to last edit position when opening files
vim.api.nvim_create_autocmd("BufReadPost", {
	group = augroup,
	callback = function()
		local mark = vim.api.nvim_buf_get_mark(0, '"')
		local lcount = vim.api.nvim_buf_line_count(0)
		if mark[1] > 0 and mark[1] <= lcount then
			pcall(vim.api.nvim_win_set_cursor, 0, mark)
		end
	end,
})

-- Lua uses literal tabs, as in this configuration. Python follows its ftplugin.
vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	pattern = { "lua" },
	callback = function()
		vim.opt_local.tabstop = 4
		vim.opt_local.shiftwidth = 4
		vim.opt_local.expandtab = false
		vim.opt_local.softtabstop = -1
	end,
})

-- Builtin cmdline autocompletion (Neovim >= 0.12): show suggestions while typing
vim.api.nvim_create_autocmd("CmdlineChanged", {
	group = augroup,
	pattern = { ":", "/", "?" },
	callback = function()
		vim.fn.wildtrigger()
	end,
})

-- Auto-resize splits when window is resized
vim.api.nvim_create_autocmd("VimResized", {
	group = augroup,
	callback = function()
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			vim.api.nvim_win_call(vim.api.nvim_tabpage_get_win(tab), function()
				vim.cmd.wincmd("=")
			end)
		end
	end,
})

vim.filetype.add({
	extension = {
		gotmpl = "gotmpl",
	},
})

vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	pattern = "markdown",
	callback = function()
		vim.opt_local.conceallevel = 2
	end,
})

-- Prose deserves wrapping, code does not. BufWinEnter is needed too: 'wrap'
-- is window-local, so switching from markdown to code in the same window
-- would otherwise keep wrapping on.
local prose_filetypes = {
	markdown = true,
	codecompanion = true,
	codecompanion_chat_input = true,
	codecompanion_input = true,
	gitcommit = true,
	text = true,
	mail = true,
	rst = true,
	asciidoc = true,
}

vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
	group = augroup,
	callback = function(args)
		local on = prose_filetypes[vim.bo[args.buf].filetype] == true
		vim.opt_local.wrap = on
		vim.opt_local.linebreak = on
	end,
})

-- Ревью перед коммитом: `git config commit.verbose true` кладёт в
-- COMMIT_EDITMSG diff застейдженного; :DiffGitCached (встроенный ftplugin
-- gitcommit) открывает тот же diff отдельным сплитом.
vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	pattern = "gitcommit",
	callback = function()
		vim.opt_local.spell = true
		vim.keymap.set("n", "<leader>gp", ":DiffGitCached<CR>", {
			buffer = true,
			desc = "Preview staged diff",
		})
	end,
})

-- Create directories when saving files
vim.api.nvim_create_autocmd("BufWritePre", {
	group = augroup,
	callback = function()
		if vim.bo.buftype ~= "" or vim.api.nvim_buf_get_name(0) == "" then
			return
		end

		local dir = vim.fn.expand("<afile>:p:h")
		if vim.fn.isdirectory(dir) == 0 then
			vim.fn.mkdir(dir, "p")
		end
	end,
})
