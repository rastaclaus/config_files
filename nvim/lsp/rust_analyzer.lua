-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
local sysroots = {}
local workspaces = {}

local function sysroot_source()
	local cargo = vim.tbl_get(vim.lsp.config.rust_analyzer, "settings", "rust-analyzer", "cargo") or {}
	if cargo.sysrootSrc then
		return cargo.sysrootSrc
	end
	local sysroot = cargo.sysroot
	if not sysroot then
		local cwd = vim.fn.getcwd()
		if sysroots[cwd] == nil then
			local ok, result = pcall(function()
				return vim.system({ "rustc", "--print", "sysroot" }, { text = true }):wait()
			end)
			sysroots[cwd] = ok and result.code == 0 and result.stdout and vim.trim(result.stdout) or false
		end
		sysroot = sysroots[cwd]
	end
	return sysroot and sysroot ~= "" and vim.fs.joinpath(sysroot, "lib/rustlib/src/rust/library") or nil
end

local function library_workspace(file)
	local cargo_home = vim.env.CARGO_HOME or vim.fs.normalize("~/.cargo")
	local rustup_home = vim.env.RUSTUP_HOME or vim.fs.normalize("~/.rustup")
	local dirs = {
		vim.fs.joinpath(rustup_home, "toolchains"),
		vim.fs.joinpath(cargo_home, "registry/src"),
		vim.fs.joinpath(cargo_home, "git/checkouts"),
		sysroot_source(),
	}
	for _, dir in ipairs(dirs) do
		if vim.fs.relpath(dir, file) then
			local clients = vim.lsp.get_clients({ name = "rust_analyzer" })
			return clients[#clients] and clients[#clients].root_dir
		end
	end
end

local function root_dir(bufnr, on_dir)
	if vim.fn.executable("cargo") ~= 1 then
		vim.notify_once("[rust_analyzer] cargo not found.", vim.log.levels.WARN)
		return
	end
	local file = vim.api.nvim_buf_get_name(bufnr)
	local existing = library_workspace(file)
	if existing then
		on_dir(existing)
		return
	end
	local crate = vim.fs.root(file, "Cargo.toml")
	if not crate then
		on_dir(vim.fs.root(file, { "rust-project.json", ".git" }))
		return
	end
	if workspaces[crate] then
		on_dir(workspaces[crate])
		return
	end

	local cmd = { "cargo", "metadata", "--no-deps", "--format-version", "1", "--manifest-path", crate .. "/Cargo.toml" }
	vim.system(cmd, { text = true }, function(output)
		vim.schedule(function()
			local ok, metadata = pcall(vim.json.decode, output.stdout or "")
			local workspace = output.code == 0 and ok and type(metadata) == "table" and metadata.workspace_root
			if workspace then
				workspaces[crate] = vim.fs.normalize(workspace)
			end
			-- Still attach to the crate if incomplete/invalid Cargo metadata prevents workspace discovery.
			on_dir(workspaces[crate] or crate)
		end)
	end)
end

local function run_single(command)
	local args = command.arguments[1].args
	local cmd = { "cargo", unpack(args.cargoArgs) }
	if args.executableArgs and #args.executableArgs > 0 then
		vim.list_extend(cmd, { "--", unpack(args.executableArgs) })
	end
	vim.system(cmd, { cwd = args.cwd, env = args.environment, text = true }, function(result)
		vim.schedule(function()
			if result.code == 0 then
				vim.notify(result.stdout, vim.log.levels.INFO)
			else
				vim.notify(result.stderr, vim.log.levels.ERROR)
			end
		end)
	end)
end

---@type vim.lsp.Config
return {
	cmd = { "rust-analyzer" },
	filetypes = { "rust" },
	root_markers = { "Cargo.toml", "rust-project.json", ".git" },
	root_dir = root_dir,
	capabilities = {
		experimental = {
			serverStatusNotification = true,
			commands = {
				commands = { "rust-analyzer.showReferences", "rust-analyzer.runSingle", "rust-analyzer.debugSingle" },
			},
		},
	},
	settings = {
		["rust-analyzer"] = {
			imports = {
				granularity = {
					group = "module",
				},
				prefix = "self",
			},
			check = {
				command = "clippy",
			},
			inlayHints = {
				lifetimeElisionHints = { enable = "always" },
			},
			cargo = {
				features = "all",
			},
			lens = {
				debug = { enable = true },
				enable = true,
				implementations = { enable = true },
				references = {
					adt = { enable = true },
					enumVariant = { enable = true },
					method = { enable = true },
					trait = { enable = true },
				},
				run = { enable = true },
				updateTest = { enable = true },
			},
		},
	},
	before_init = function(params, config)
		-- Rust Analyzer expects its settings in initializationOptions as well.
		params.initializationOptions = vim.tbl_get(config, "settings", "rust-analyzer")
		vim.lsp.commands["rust-analyzer.runSingle"] = run_single
	end,
	on_attach = function(_, bufnr)
		vim.api.nvim_buf_create_user_command(bufnr, "LspCargoReload", function()
			for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "rust_analyzer" })) do
				vim.notify("Reloading Cargo workspace")
				---@diagnostic disable-next-line: param-type-mismatch
				client:request("rust-analyzer/reloadWorkspace", nil, function(err)
					if err then
						return vim.notify(err.message, vim.log.levels.ERROR)
					end
					vim.notify("Cargo workspace reloaded")
				end, bufnr)
			end
		end, { desc = "Reload current Cargo workspace" })
	end,
}
