-- Better LSP UI
vim.diagnostic.config({
	signs = {
		text = {
			[vim.diagnostic.severity.ERROR] = "✗",
			[vim.diagnostic.severity.WARN] = "⚠",
			[vim.diagnostic.severity.INFO] = "ℹ",
			[vim.diagnostic.severity.HINT] = "💡",
		},
	},
	underline = true,
	update_in_insert = false,
	severity_sort = true,
	float = {
		source = true,
	},
})

local servers = {
	"lua_ls",
	"ruff",
	"ty",
	"gopls",
	"rust_analyzer",
	"jsonls",
	"yamlls",
	"dockerls",
	"clangd",
	"bashls",
	"marksman",
	"texlab",
	"tombi",
}

local project = require("project")

for _, name in ipairs(servers) do
	local config = vim.lsp.config[name]
	local root_dir, markers = config.root_dir, config.root_markers
	vim.lsp.config(name, {
		root_dir = function(buf, on_dir)
			-- Not calling on_dir prevents both server startup and didOpen.
			if vim.b[buf].bigfile_full then
				return
			end
			if type(root_dir) == "function" then
				root_dir(buf, function(root)
					if vim.api.nvim_buf_is_valid(buf) and not vim.b[buf].bigfile_full then
						on_dir(root)
					end
				end)
			else
				on_dir(root_dir or (markers and project.root(buf, markers)))
			end
		end,
	})
end

local completion_method = "textDocument/completion"
local completion_state = {}
local group = vim.api.nvim_create_augroup("UserLspCompletion", { clear = true })

-- The size is set by the earlier BufReadPre handler in autocmd.lua. A reload
-- can cross the limit while a client is already attached to the buffer.
vim.api.nvim_create_autocmd("BufReadPre", {
	group = group,
	callback = function(event)
		if not vim.b[event.buf].bigfile_full then
			return
		end
		for _, client in ipairs(vim.lsp.get_clients({ bufnr = event.buf })) do
			vim.lsp.buf_detach_client(event.buf, client.id)
		end
	end,
})

vim.api.nvim_create_autocmd("LspAttach", {
	group = group,
	callback = function(event)
		local buf = event.buf
		local id = event.data.client_id
		local client = vim.lsp.get_client_by_id(id)
		if not client or not client:supports_method(completion_method, buf) then
			return
		end
		local bo = vim.bo[buf]
		local state = completion_state[buf]
		if not state then
			state = { clients = {} }
			completion_state[buf] = state
			-- Core sets omnifunc before LspAttach. Do not replace a custom one.
			if bo.omnifunc == vim.lsp.omnifunc then
				state.options = { complete = bo.complete, autocomplete = bo.autocomplete }
				bo.complete = "o"
				bo.autocomplete = true
			end
		end
		state.clients[id] = true
		-- Keep LSP's snippet/import side effects without a second autotrigger.
		vim.lsp.completion.enable(true, id, buf)
	end,
})

vim.api.nvim_create_autocmd("LspDetach", {
	group = group,
	callback = function(event)
		local buf = event.buf
		local state = completion_state[buf]
		if not state or not state.clients[event.data.client_id] then
			return
		end
		-- During LspDetach the departing client is still reported as attached.
		state.clients[event.data.client_id] = nil
		if next(state.clients) then
			return
		end
		completion_state[buf] = nil
		local bo = vim.bo[buf]
		if state.options then
			if bo.complete == "o" then
				bo.complete = state.options.complete
			end
			if bo.autocomplete == true then
				bo.autocomplete = state.options.autocomplete
			end
		end
		if bo.omnifunc == vim.lsp.omnifunc then
			bo.omnifunc = nil
		end
	end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
	group = group,
	callback = function(event)
		completion_state[event.buf] = nil
	end,
})

vim.lsp.enable(servers)

-- Builtin :lsp subcommands (Neovim >= 0.12) instead of the removed :LspInfo family
vim.keymap.set("n", "<leader>lsp", ":checkhealth vim.lsp<CR>", { desc = "LSP health" })
vim.keymap.set("n", "<leader>lsd", ":lsp stop<CR>", { desc = "LSP stop" })
vim.keymap.set("n", "<leader>lse", ":lsp enable<CR>", { desc = "LSP enable" })
vim.keymap.set("n", "<leader>lsr", ":lsp restart<CR>", { desc = "LSP restart" })

-- Format on request only (no BufWritePre hook). In visual mode this formats the
-- selection when the server supports range formatting. Python is formatted by
-- Ruff only; ty is a type checker and does not advertise formatting.
vim.keymap.set({ "n", "v" }, "<leader>lf", function()
	vim.lsp.buf.format({
		filter = function(client)
			return vim.bo.filetype ~= "python" or client.name == "ruff"
		end,
	})
end, { desc = "Format buffer/selection" })
