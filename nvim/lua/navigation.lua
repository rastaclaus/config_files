local function map(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { desc = desc })
end

local function open_quickfix()
	vim.cmd.copen()
	vim.cmd("wincmd L")
	vim.cmd("vertical resize " .. math.max(1, math.floor(vim.o.columns / 2)))
end

-- Picker calls stay lazy: plugins.picker only loads fzf-lua when a picker is
-- actually opened, so requiring it here is cheap.
local function picker_pick(name, opts)
	local ok, picker = pcall(require, "plugins.picker")
	if not ok or type(picker.pick) ~= "function" then
		return false
	end
	local called, handled = pcall(picker.pick, name, opts)
	return called and handled == true
end

local function picker_diagnostics(kind)
	local ok, picker = pcall(require, "plugins.picker")
	if ok and type(picker.diagnostics) == "function" then
		local called, handled = pcall(picker.diagnostics, kind)
		if called then
			-- The helper already ran the native fallback when needed.
			return handled == true
		end
	end
	if kind == "workspace" then
		vim.diagnostic.setqflist({ title = "Workspace diagnostics" })
	else
		vim.diagnostic.setloclist({ title = "Buffer diagnostics" })
	end
	return false
end

map("<leader>fqq", function()
	picker_diagnostics("document")
end, "Find buffer diagnostics (fzf-lua, fallback location list)")
map("<leader>fqw", function()
	if picker_diagnostics("workspace") then
		return
	end
	if vim.fn.getqflist({ size = 0 }).size > 0 then
		open_quickfix()
	end
end, "Find workspace diagnostics (fzf-lua, fallback quickfix)")
map("<leader>fqc", function()
	local list = vim.fn.getqflist({ winid = 0, size = 0 })
	if list.winid ~= 0 then
		vim.cmd.cclose()
	elseif list.size > 0 then
		open_quickfix()
	else
		vim.notify("Quickfix list is empty")
	end
end, "Toggle quickfix list")
map("<leader>fql", function()
	local list = vim.fn.getloclist(0, { winid = 0, size = 0 })
	if list.winid ~= 0 then
		vim.cmd.lclose()
	elseif list.size > 0 then
		vim.cmd.lopen()
	else
		vim.notify("Location list is empty")
	end
end, "Toggle window location list")

vim.api.nvim_create_autocmd("FileType", {
	pattern = "qf",
	callback = function(event)
		vim.keymap.set("n", "q", "<Cmd>close<CR>", { buf = event.buf, desc = "Close result list" })
	end,
})
vim.keymap.set("c", "<C-x><C-f>", function()
	return vim.fn.getcmdtype() == ":" and "<C-z>" or "<C-f>"
end, { expr = true, desc = "Complete a file path in the command line" })

-- Prefer fzf-lua pickers while a client handles the request, keep the builtin
-- LSP jump when fzf-lua is unavailable, and fall back to local search when no
-- client is attached.
for _, jump in ipairs({
	{ "gd", "definition", "lsp_definitions" },
	{ "gD", "declaration", "lsp_declarations" },
}) do
	local lhs, method, provider = unpack(jump)
	map(lhs, function()
		if #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/" .. method }) > 0 then
			if not picker_pick(provider) then
				vim.lsp.buf[method]()
			end
		else
			vim.cmd.normal({ vim.v.count1 .. lhs, bang = true })
		end
	end, "LSP " .. method .. " (fzf-lua or builtin, or local search)")
end
