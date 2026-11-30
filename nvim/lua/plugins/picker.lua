-- fzf-lua: fuzzy files, grep and buffers on top of the native commands.
--
-- The module is loaded lazily: `require("fzf-lua")` costs ~15 ms, so it happens
-- on the first picker keypress instead of at startup. If the module or the
-- binaries are missing, the native implementations from lua/navigation.lua are
-- used instead.
local nav = require("navigation")

local M = {}

local setup_opts = {
	defaults = {
		-- Text-only UI: this config does not assume a Nerd Font.
		file_icons = false,
		git_icons = false,
		color_icons = false,
	},
	files = {
		-- Same inventory as the native :ProjectFile index: ignore rules apply,
		-- hidden files are listed, .git itself is not.
		cmd = "rg --files --hidden --glob '!.git'",
	},
	-- After the first picker call vim.ui.select (LSP code actions, rename
	-- prompts) also uses fzf. Kept in the lazy setup to avoid an eager load.
	ui_select = {},
}

local loaded = false
local warned = false

local function load()
	if not loaded then
		require("fzf-lua").setup(setup_opts)
		loaded = true
	end
	return require("fzf-lua")
end

local function notify_once(err)
	if warned then
		return
	end
	warned = true
	vim.notify("fzf-lua: " .. tostring(err), vim.log.levels.WARN)
end

local function project_cwd()
	local ok, root = pcall(nav.project_root)
	return ok and root or vim.fn.getcwd()
end

-- `fallback` runs when fzf-lua cannot be loaded, so the native behaviour of the
-- key never disappears.
local function map(lhs, run, desc, fallback)
	vim.keymap.set("n", lhs, function()
		local ok, err = pcall(run)
		if ok then
			return
		end
		notify_once(err)
		if fallback then
			fallback()
		end
	end, { desc = desc })
end

local function picker(name, opts)
	return function()
		load()[name](opts and opts() or nil)
	end
end

function M.setup()
	if vim.fn.executable("fzf") == 0 or vim.fn.executable("rg") == 0 then
		vim.notify("plugins: fzf/rg not found, keeping native file search", vim.log.levels.WARN)
		return
	end

	map("<leader>ff", picker("files", function()
		return { cwd = project_cwd() }
	end), "Find project file", nav.find_file)
	map("<leader>fg", picker("live_grep", function()
		return { cwd = project_cwd() }
	end), "Live grep project", function()
		vim.cmd("GrepProject")
	end)
	map("<leader>fG", picker("grep_project", function()
		return { cwd = project_cwd() }
	end), "Grep project into quickfix")
	map("<leader>fb", picker("buffers"), "Find buffer", function()
		vim.api.nvim_feedkeys(vim.keycode(":buffer <C-z>"), "in", false)
	end)
	map("<leader>fr", picker("resume"), "Resume last picker")
	map("<leader>fh", picker("help_tags"), "Search help")
	map("<leader>fd", picker("diagnostics_document"), "Buffer diagnostics")
end

return M
