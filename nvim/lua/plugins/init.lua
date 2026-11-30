-- Optional plugin layer, installed with the builtin vim.pack (Neovim >= 0.12).
--
-- Nothing here is required for the config to work: lua/navigation.lua keeps the
-- native :ProjectFile / :GrepProject commands, and the picker module overrides
-- the <leader>f* maps only after fzf-lua has loaded successfully.
-- Set NVIM_NO_PLUGINS=1 to skip the layer entirely (debugging, minimal boots).
if vim.env.NVIM_NO_PLUGINS then
	return
end

local gh = function(name)
	return "https://github.com/" .. name
end

local ok, err = pcall(vim.pack.add, {
	-- No semver tags upstream: nvim-pack-lock.json freezes the exact revision.
	{ src = gh("ibhagwan/fzf-lua") },
	{ src = gh("folke/which-key.nvim"), version = vim.version.range("3") },
}, { confirm = false })

if not ok then
	vim.notify("plugins: " .. tostring(err), vim.log.levels.WARN)
	return
end

require("plugins.picker").setup()
require("plugins.hints").setup()
