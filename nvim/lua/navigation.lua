local function map(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { desc = desc })
end

local function open_quickfix()
	vim.cmd.copen()
	vim.cmd("wincmd L")
	vim.cmd("vertical resize " .. math.max(1, math.floor(vim.o.columns / 2)))
end

map("<leader>fqq", function()
	vim.diagnostic.setloclist({ title = "Buffer diagnostics" })
end, "Find buffer diagnostics in location list")
map("<leader>fqw", function()
	vim.diagnostic.setqflist({ title = "Workspace diagnostics" })
	if vim.fn.getqflist({ winid = 0 }).winid ~= 0 then
		open_quickfix()
	end
end, "Find workspace diagnostics in quickfix")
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

-- Keep builtin gd/gD when no attached client handles the request.
for _, jump in ipairs({ { "gd", "definition" }, { "gD", "declaration" } }) do
	local lhs, method = unpack(jump)
	map(lhs, function()
		if #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/" .. method }) > 0 then
			vim.lsp.buf[method]()
		else
			vim.cmd.normal({ vim.v.count1 .. lhs, bang = true })
		end
	end, "LSP " .. method .. " (or local search)")
end
