if vim.env.NVIM_NO_PLUGINS then
	return
end

local gh = function(name)
	return "https://github.com/" .. name
end

local ok, err = pcall(vim.pack.add, {
	-- Палитра gruvbox для Neovim; встроенный retrobox остаётся fallback'ом.
	{ src = gh("ellisonleao/gruvbox.nvim"), version = vim.version.range("2") },
	-- No semver tags upstream: nvim-pack-lock.json freezes the exact revision.
	{ src = gh("ibhagwan/fzf-lua") },
	{ src = gh("folke/which-key.nvim"), version = vim.version.range("3") },
	-- The last tag is 0.10.0 (Sep 2025); master carries the pairing fixes made
	-- since then, so track the branch and let the lock file pin the revision.
	{ src = gh("windwp/nvim-autopairs") },
	{ src = gh("kylechui/nvim-surround"), version = vim.version.range("4") },
	{ src = gh("stevearc/oil.nvim") },
	{ src = gh("refractalize/oil-git-status.nvim") },
	{ src = gh("lewis6991/gitsigns.nvim") },
	-- Diff и Git-ревью (выбор базы, commit panel, конфликты, log/branches);
	-- знаки на полях, blame и статуслайн остаются за gitsigns.
	{ src = gh("CoreyKaylor/diffbandit.nvim"), version = vim.version.range("0") },
	{ src = gh("nvim-lua/plenary.nvim") },
	{ src = gh("olimorris/codecompanion.nvim"), version = vim.version.range("20") },
}, { confirm = false })

if not ok then
	vim.notify("plugins: " .. tostring(err), vim.log.levels.WARN)
	return
end

require("plugins.picker").setup()
require("plugins.hints").setup()
require("plugins.autopairs").setup()
require("plugins.surround").setup()
require("plugins.oil")
require("plugins.gitsigns")
require("plugins.diffbandit")
require("plugins.codecompanion").setup()
