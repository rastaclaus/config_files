-- Общая база сравнения для Gitsigns и DiffBandit: одна на репозиторий,
-- запоминается до выхода из Neovim. [index] означает рабочую копию против
-- индекса (то есть только незастейдженные изменения).
local bases = {}
local index = "[index]"

local M = {}
M.index = index

-- Корень репозитория для буфера: Gitsigns кладёт его в gitsigns_status_dict,
-- остальное (буферы без Gitsigns, cwd) ищем по .git.
function M.root(buf)
	local root = (vim.b[buf].gitsigns_status_dict or {}).root
	if root and root ~= "" then
		return root
	end
	return vim.fs.root(buf, ".git") or vim.fs.root(vim.fn.getcwd(), ".git")
end

function M.get(root)
	return bases[root] or index
end

local function apply_gs(buf, ref)
	vim.api.nvim_buf_call(buf, function()
		require("gitsigns").change_base(ref ~= index and ref or nil)
	end)
end

-- Применить запомненную базу к буферу после того, как Gitsigns к нему
-- подключился (вызывается из on_attach).
function M.apply_stored(buf)
	local root = M.root(buf)
	local ref = root and bases[root]
	if not ref then
		return
	end
	vim.schedule(function()
		if vim.api.nvim_buf_is_loaded(buf) and M.root(buf) == root then
			apply_gs(buf, ref)
		end
	end)
end

-- Аргументы для diffbandit.git()/git_file()/git_panel(): [index] это обычный
-- diff рабочей копии против индекса, названная ревизия сравнивается целиком
-- (стейдж + рабочая копия) с этой базой.
function M.opts(root)
	local ref = root and bases[root]
	if not ref or ref == index then
		return { mode = "unstaged" }
	end
	return { mode = "all", base = ref }
end

-- fzf-lua пикер базы: [index], HEAD, refs и 200 последних коммитов.
-- Выбранная база сразу применяется ко всем буферам репозитория в Gitsigns.
function M.pick()
	local root = M.root(0)
	if not root then
		vim.notify("Not in a Git repository", vim.log.levels.WARN)
		return
	end
	if vim.fn.executable("fzf") == 0 then
		vim.notify("Git base picker requires fzf", vim.log.levels.WARN)
		return
	end
	local picker = require("plugins.picker").get()

	local refs = { index, "HEAD" }
	local result = vim.system(
		{ "git", "for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes", "refs/tags" },
		{ cwd = root, text = true }
	):wait(1000)
	if result.code ~= 0 then
		local message = vim.trim(result.stderr or "")
		vim.notify(message ~= "" and message or "Could not list Git refs", vim.log.levels.ERROR)
		return
	end
	vim.list_extend(refs, vim.split(result.stdout, "\n", { trimempty = true }))
	local commits = vim.system(
		{ "git", "log", "--all", "--no-show-signature", "-n", "200", "--format=%H%x09%h%x09%s" },
		{ cwd = root, text = true }
	):wait(1000)
	local revisions = {}
	if commits.code == 0 then
		for sha, short, subject in commits.stdout:gmatch("(%x+)\t(%x+)\t([^\n]*)\n") do
			local label = vim.trim(short .. "  " .. subject:gsub("%c", " "))
			refs[#refs + 1] = label
			revisions[label] = sha
		end
	else
		vim.notify("Could not list Git commits; showing refs only", vim.log.levels.WARN)
	end
	picker.fzf_exec(refs, {
		prompt = "Git base (" .. M.get(root) .. ")> ",
		actions = {
			enter = function(selected)
				local ref = revisions[selected[1]] or selected[1]
				if not ref then
					return
				end
				bases[root] = ref
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_loaded(buf) and M.root(buf) == root then
						apply_gs(buf, ref)
					end
				end
				vim.notify("Git base: " .. selected[1])
			end,
		},
	})
end

return M
