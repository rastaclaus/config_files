-- DiffBandit: просмотр diff, Git-ревью, commit panel и резолвинг конфликтов.
-- Gitsigns остаётся для знаков на полях, blame и ханков в обычных буферах.
--
-- Модуль и setup() загружаются лениво: require("diffbandit") тянет почти все
-- подсистемы и добавляет ~60 мс к старту, поэтому конфиг применяется на
-- VimEnter или при первом вызове маппинга. Команды :DiffBandit* плагин сам
-- загружает по требованию (plugin/diffbandit.lua).
local gitbase = require("gitbase")

local configured = false

local function setup()
	if configured then
		return require("diffbandit")
	end
	configured = true
	local ok, diffbandit = pcall(require, "diffbandit")
	if not ok then
		configured = false
		vim.notify("diffbandit: " .. tostring(diffbandit), vim.log.levels.WARN)
		return nil
	end
	diffbandit.setup({
		git = {
			include_untracked = true,
			find_renames = true,
		},
		merge = {
			result_initial_content = "base",
			resolve_on_write = true,
			auto_resolve_simple = false,
			auto_apply_non_conflicting = false,
		},
	})
	return diffbandit
end

vim.api.nvim_create_autocmd("VimEnter", {
	group = vim.api.nvim_create_augroup("DiffBanditConfig", { clear = true }),
	once = true,
	callback = setup,
})

local function map(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { desc = desc })
end

-- Lua API сообщает об ошибках парой (nil, err), а маппинг не должен молча
-- терять причину (не Git-репозиторий, нет конфликта в файле и т.п.).
local function api(fn)
	return function()
		local diffbandit = setup()
		if not diffbandit then
			return
		end
		local result, err = fn(diffbandit)
		if not result and err then
			vim.notify(tostring(err), vim.log.levels.ERROR)
		end
	end
end

map("<leader>hD", gitbase.pick, "Choose Git base for repository")
map("<leader>hd", api(function(diffbandit)
	return diffbandit.git(gitbase.opts(gitbase.root(0)))
end), "Diff repository against Git base")
map("<leader>hf", api(function(diffbandit)
	return diffbandit.git_file(nil, gitbase.opts(gitbase.root(0)))
end), "Diff current file against Git base")

map("<leader>gg", api(function(diffbandit)
	return diffbandit.git_panel({ root = gitbase.root(0), mode = "all" })
end), "Git changes and commit panel")
map("<leader>gl", api(function(diffbandit)
	return diffbandit.git_log({ root = gitbase.root(0) })
end), "Git log")
map("<leader>gb", api(function(diffbandit)
	return diffbandit.git_branches({ root = gitbase.root(0) })
end), "Git branches")
map("<leader>gS", api(function(diffbandit)
	return diffbandit.git_stashes({ root = gitbase.root(0) })
end), "Git stashes")
map("<leader>gO", api(function(diffbandit)
	return diffbandit.git_reflog({ root = gitbase.root(0) })
end), "Git reflog")
map("<leader>gr", api(function(diffbandit)
	return diffbandit.git_rebase(nil, { root = gitbase.root(0) })
end), "Git interactive rebase")
map("<leader>gm", api(function(diffbandit)
	return diffbandit.git_menu({ root = gitbase.root(0) })
end), "Git menu")
map("<leader>gM", api(function(diffbandit)
	return diffbandit.merge()
end), "Resolve merge conflicts in current file")
