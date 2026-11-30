-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
---@type vim.lsp.Config
return {
	cmd = function(dispatchers, config)
		local cmd = "yaml-language-server"
		if config.root_dir then
			local local_cmd = vim.fs.joinpath(config.root_dir, "node_modules/.bin", cmd)
			if vim.fn.executable(local_cmd) == 1 then
				cmd = local_cmd
			end
		end
		return vim.lsp.rpc.start({ cmd, "--stdio" }, dispatchers)
	end,
	filetypes = { "yaml", "yaml.docker-compose", "yaml.gitlab", "yaml.helm-values" },
	root_markers = { ".git" },
	settings = {
		redhat = { telemetry = { enabled = false } },
		yaml = { format = { enable = true } },
	},
	on_init = function(client)
		-- Advertise formatting during LspAttach, before the server gets our settings.
		client.server_capabilities.documentFormattingProvider = true
	end,
}
