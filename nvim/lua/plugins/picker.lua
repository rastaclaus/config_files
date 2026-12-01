local M = {}
local markers = { ".git", { "Cargo.toml", "go.mod", "package.json", "pyproject.toml", "Makefile" } }

local function project_cwd()
	local cwd = vim.fn.getcwd()
	if vim.fn.haslocaldir(-1, -1, 0) == 1 and vim.bo.filetype ~= "directory" then
		return cwd
	end
	local name = vim.api.nvim_buf_get_name(0)
	local start = vim.bo.buftype == "" and vim.bo.filetype ~= "directory"
		and name ~= "" and not name:match("^%a[%w+.-]*://") and vim.fs.dirname(name) or cwd
	return vim.fs.root(start, markers)
		or (cwd ~= vim.uv.os_homedir() and cwd ~= vim.fs.dirname(cwd) and vim.fs.relpath(cwd, start) and cwd)
		or start
end

local fzf
function M.get()
	if fzf then
		return fzf
	end
	fzf = require("fzf-lua")
	fzf.setup({
		defaults = { file_icons = false, git_icons = false, color_icons = false },
		files = { cmd = "rg --no-config --files --hidden --glob '!.git'" },
		ui_select = {},
	})
	return fzf
end

function M.setup()
	if vim.fn.executable("fzf") == 0 or vim.fn.executable("rg") == 0 then
		vim.notify("fzf-lua requires fzf and rg", vim.log.levels.WARN)
		return
	end
	for _, picker in ipairs({
		{ "ff", "files", "Find project file", true },
		{ "fg", "live_grep", "Live grep project", true },
		{ "fb", "buffers", "Find buffer" },
		{ "fr", "resume", "Resume last picker" },
		{ "fh", "help_tags", "Search help" },
		{ "fd", "diagnostics_document", "Buffer diagnostics" },
	}) do
		local key, name, desc, project = unpack(picker)
		vim.keymap.set("n", "<leader>" .. key, function()
			M.get()[name](project and { cwd = project_cwd() } or nil)
		end, { desc = desc })
	end
end

return M
