-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
local function status_request(method, label, statuses)
	return function(client, bufnr)
		local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
		client:request(method, params, function(err, result)
			if err then
				return vim.notify(err.message, vim.log.levels.ERROR)
			end
			local status = result and (statuses[result.status] or tostring(result.status)) or "Unknown"
			vim.notify(label .. " " .. status, vim.log.levels.INFO)
		end, bufnr)
	end
end

local function cancel_build(client, bufnr)
	client:exec_cmd({ title = "Cancel build", command = "texlab.cancelBuild" }, { bufnr = bufnr })
end

local function dependency_graph(client, bufnr)
	client:exec_cmd(
		{ title = "Show dependency graph", command = "texlab.showDependencyGraph" },
		{ bufnr = bufnr },
		function(err, result)
			if err then
				return vim.notify(err.message, vim.log.levels.ERROR)
			end
			vim.notify("The dependency graph has been generated:\n" .. result, vim.log.levels.INFO)
		end
	)
end

local function clean(kind)
	return function(client, bufnr)
		client:exec_cmd({
			title = "Clean " .. kind,
			command = "texlab.clean" .. kind,
			arguments = { { uri = vim.uri.from_buf(bufnr) } },
		}, { bufnr = bufnr }, function(err)
			if err then
				return vim.notify(("Failed to clean %s files: %s"):format(kind, err.message), vim.log.levels.ERROR)
			end
			vim.notify("Cleaned " .. kind .. " files", vim.log.levels.INFO)
		end)
	end
end

local function find_environments(client, bufnr)
	client:exec_cmd({
		title = "Find environments",
		command = "texlab.findEnvironments",
		arguments = { vim.lsp.util.make_position_params(0, client.offset_encoding) },
	}, { bufnr = bufnr }, function(err, result)
		if err then
			return vim.notify(err.message, vim.log.levels.ERROR)
		end
		local lines = {}
		for i, env in ipairs(result or {}) do
			lines[i] = string.rep(" ", i - 1) .. env.name.text
		end
		if #lines > 0 then
			vim.lsp.util.open_floating_preview(lines, "", { focusable = false, focus = false, title = "Environments" })
		end
	end)
end

local function change_environment(client, bufnr)
	local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
	vim.ui.input({ prompt = "New environment name: " }, function(input)
		if input == nil then
			return
		elseif input == "" then
			return vim.notify("No environment name provided", vim.log.levels.WARN)
		end
		client:exec_cmd({
			title = "Change environment",
			command = "texlab.changeEnvironment",
			arguments = {
				{
					textDocument = params.textDocument,
					position = params.position,
					newName = input,
				},
			},
		}, { bufnr = bufnr })
	end)
end

local commands = {
	{
		"Build",
		status_request("textDocument/build", "Build", { [0] = "Success", "Error", "Failure", "Cancelled" }),
		"Build the current buffer",
	},
	{
		"Forward",
		status_request("textDocument/forwardSearch", "Search", { [0] = "Success", "Error", "Failure", "Unconfigured" }),
		"Forward search from current position",
	},
	{ "CancelBuild", cancel_build, "Cancel the current build" },
	{ "DependencyGraph", dependency_graph, "Show the dependency graph" },
	{ "CleanArtifacts", clean("Artifacts"), "Clean the artifacts" },
	{ "CleanAuxiliary", clean("Auxiliary"), "Clean the auxiliary files" },
	{ "FindEnvironments", find_environments, "Find the environments at current position" },
	{ "ChangeEnvironment", change_environment, "Change the environment at current position" },
}

---@type vim.lsp.Config
return {
	cmd = { "texlab" },
	filetypes = { "tex", "plaintex", "bib" },
	root_markers = { ".git", ".latexmkrc", "latexmkrc", ".texlabroot", "texlabroot", "Tectonic.toml" },
	settings = {
		texlab = {
			build = {
				executable = "latexmk",
				args = { "-pdf", "-interaction=nonstopmode", "-synctex=1", "%f" },
				onSave = false,
				forwardSearchAfter = false,
			},
			forwardSearch = { args = {} },
			chktex = { onOpenAndSave = false, onEdit = false },
			diagnosticsDelay = 300,
			latexFormatter = "latexindent",
			latexindent = { modifyLineBreaks = false },
			bibtexFormatter = "texlab",
			formatterLineLength = 80,
		},
	},
	on_attach = function(client, bufnr)
		for _, command in ipairs(commands) do
			local name, run, desc = unpack(command)
			vim.api.nvim_buf_create_user_command(bufnr, "LspTexlab" .. name, function()
				run(client, bufnr)
			end, { desc = desc })
		end
	end,
}
