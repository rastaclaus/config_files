local M = {}
local project = require("project")

local function project_cwd()
	local cwd = vim.fn.getcwd()
	if vim.fn.haslocaldir(-1, -1, 0) == 1 and vim.bo.filetype ~= "directory" then
		return cwd
	end
	local name = vim.api.nvim_buf_get_name(0)
	local start = vim.bo.buftype == "" and vim.bo.filetype ~= "directory"
		and name ~= "" and not name:match("^%a[%w+.-]*://") and vim.fs.dirname(name) or cwd
	return project.root(start)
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
		-- Intentionally global: fzf backs every vim.ui.select prompt, including
		-- code actions invoked by the built-in gra mapping.
		ui_select = {},
	})
	return fzf
end

function M.available()
	if vim.fn.executable("fzf") ~= 1 or vim.fn.executable("rg") ~= 1 then
		return false
	end
	return (pcall(require, "fzf-lua"))
end

-- Run one fzf-lua picker. Returns true only when fzf-lua handled the call;
-- callers keep their native Neovim fallback otherwise.
function M.pick(name, opts)
	if not M.available() then
		return false
	end
	local ok, fzf_mod = pcall(M.get)
	if not ok or type(fzf_mod) ~= "table" or type(fzf_mod[name]) ~= "function" then
		return false
	end
	local called, err = pcall(fzf_mod[name], opts)
	if not called then
		vim.notify(string.format("fzf-lua %s failed: %s", name, err), vim.log.levels.ERROR)
		return false
	end
	return true
end

-- LSP lists are pickers in Neovim, but the server can be missing or not
-- support the request. Check the capability first and keep the built-in
-- vim.lsp.buf handler as the fallback.
local lsp_pickers = {
	references = {
		method = "textDocument/references",
		picker = "lsp_references",
		fallback = "references",
	},
	implementations = {
		method = "textDocument/implementation",
		picker = "lsp_implementations",
		fallback = "implementation",
	},
	typedefs = {
		method = "textDocument/typeDefinition",
		picker = "lsp_typedefs",
		fallback = "type_definition",
	},
	document_symbols = {
		method = "textDocument/documentSymbol",
		picker = "lsp_document_symbols",
		fallback = "document_symbol",
	},
}

function M.lsp(name, opts)
	local request = lsp_pickers[name]
	if not request then
		return false
	end
	opts = opts or {}
	local buf = opts.bufnr or vim.api.nvim_get_current_buf()
	if #vim.lsp.get_clients({ bufnr = buf, method = request.method }) == 0 then
		vim.lsp.buf[request.fallback]()
		return true
	end
	opts.bufnr = buf
	if not M.pick(request.picker, opts) then
		vim.lsp.buf[request.fallback]()
	end
	return true
end

-- Diagnostics read the shared diagnostic cache, not an LSP request. Keep the
-- native location/quickfix list when fzf-lua is unavailable or fails.
function M.diagnostics(kind)
	local workspace = kind == "workspace"
	local picker = workspace and "diagnostics_workspace" or "diagnostics_document"
	if M.pick(picker) then
		return true
	end
	if workspace then
		vim.diagnostic.setqflist({ title = "Workspace diagnostics" })
	else
		vim.diagnostic.setloclist({ title = "Buffer diagnostics" })
	end
	return false
end

function M.setup()
	if not M.available() then
		vim.notify("fzf-lua requires fzf, rg and the fzf-lua plugin", vim.log.levels.WARN)
		return
	end
	-- Register fzf as vim.ui.select now. The setup used to be lazy, so the
	-- built-in gra code-action prompt bypassed fzf until a picker was opened.
	local ok, err = pcall(M.get)
	if not ok then
		vim.notify("fzf-lua setup failed: " .. tostring(err), vim.log.levels.WARN)
		return
	end
	for _, mapping in ipairs({
		{ "grr", "references", "LSP references (fzf-lua)" },
		{ "gri", "implementations", "LSP implementations (fzf-lua)" },
		{ "grt", "typedefs", "LSP type definitions (fzf-lua)" },
		{ "gO", "document_symbols", "LSP document symbols (fzf-lua)" },
	}) do
		local lhs, name, desc = unpack(mapping)
		vim.keymap.set("n", lhs, function()
			M.lsp(name)
		end, { desc = desc })
	end
	for _, picker in ipairs({
		{ "ff", "files", "Find project file", true },
		{ "fg", "live_grep", "Live grep project", true },
		{ "fb", "buffers", "Find buffer" },
		{ "fr", "resume", "Resume last picker" },
		{ "fh", "help_tags", "Search help" },
	}) do
		local key, name, desc, project = unpack(picker)
		vim.keymap.set("n", "<leader>" .. key, function()
			M.get()[name](project and { cwd = project_cwd() } or nil)
		end, { desc = desc })
	end
	vim.keymap.set("n", "<leader>fd", function()
		M.diagnostics("document")
	end, { desc = "Buffer diagnostics" })
end

return M
