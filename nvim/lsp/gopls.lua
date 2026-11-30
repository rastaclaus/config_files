-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
local go_paths
local pending = {}

local function with_go_paths(callback)
	if go_paths then
		callback(go_paths)
		return
	end
	table.insert(pending, callback)
	if #pending > 1 then
		return
	end

	local function finish(paths)
		go_paths = paths
		local callbacks = pending
		pending = {}
		for _, cb in ipairs(callbacks) do
			cb(paths)
		end
	end

	local started = pcall(
		vim.system,
		{ "go", "env", "-json", "GOROOT", "GOMODCACHE" },
		{ text = true },
		function(result)
			vim.schedule(function()
				local ok, paths = pcall(vim.json.decode, result.stdout or "")
				finish(result.code == 0 and ok and type(paths) == "table" and paths or {})
			end)
		end
	)
	if not started then
		finish({})
	end
end

local function in_dir(dir, file)
	return dir and dir ~= "" and vim.fs.relpath(dir, file) ~= nil
end

---@type vim.lsp.Config
return {
	cmd = { "gopls" },
	filetypes = { "go", "gomod", "gowork", "gotmpl" },
	root_dir = function(bufnr, on_dir)
		local file = vim.api.nvim_buf_get_name(bufnr)
		with_go_paths(function(paths)
			local stdlib = paths.GOROOT and paths.GOROOT ~= "" and vim.fs.joinpath(paths.GOROOT, "src")
			if in_dir(paths.GOMODCACHE, file) or in_dir(stdlib, file) then
				-- Use the latest active workspace for Go library files.
				local clients = vim.lsp.get_clients({ name = "gopls" })
				if #clients > 0 then
					on_dir(clients[#clients].root_dir)
					return
				end
			end
			on_dir(vim.fs.root(file, { "go.work", "go.mod", ".git" }))
		end)
	end,
	settings = {
		gopls = { semanticTokens = true },
	},
}
