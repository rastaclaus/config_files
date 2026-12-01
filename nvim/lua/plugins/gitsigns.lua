local gs = require("gitsigns")
local bases = {}
local index = "[index]"
local signs = {
	add = { text = "┃" }, change = { text = "┃" }, delete = { text = "_" },
	topdelete = { text = "‾" }, changedelete = { text = "~" }, untracked = { text = "┆" },
}

local function diff()
	gs.diffthis(nil, { vertical = true })
end

local function git_root(buf)
	return (vim.b[buf].gitsigns_status_dict or {}).root
end

local function repo_picker()
	local root = git_root(0) or vim.fs.root(0, ".git") or vim.fs.root(vim.fn.getcwd(), ".git")
	if not root then
		vim.notify("Not in a Git repository", vim.log.levels.WARN)
		return
	end
	if vim.fn.executable("fzf") == 0 then
		vim.notify("Git base picker requires fzf", vim.log.levels.WARN)
		return
	end
	return root, require("plugins.picker").get()
end

local function apply_base(buf, ref)
	vim.api.nvim_buf_call(buf, function()
		gs.change_base(ref ~= index and ref or nil)
	end)
end

local function pick_base()
	local root, picker = repo_picker()
	if not root then
		return
	end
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
		prompt = "Git base (" .. (bases[root] or index) .. ")> ",
		actions = {
			enter = function(selected)
				local ref = revisions[selected[1]] or selected[1]
				if not ref then
					return
				end
				bases[root] = ref
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_loaded(buf) and git_root(buf) == root then
						apply_base(buf, ref)
					end
				end
				vim.notify("Git base: " .. selected[1])
			end,
		},
	})
end

local function repo_diff()
	local root, picker = repo_picker()
	if not root then
		return
	end
	local base = bases[root] or index
	local sha = ""
	if base ~= index then
		local result = vim.system({ "git", "rev-parse", "--verify", "--end-of-options", base .. "^{commit}" },
			{ cwd = root, text = true }):wait(1000)
		sha = vim.trim(result.stdout or "")
		if result.code ~= 0 or not sha:match("^%x+$") then
			vim.notify("Invalid Git base: " .. base, vim.log.levels.ERROR)
			return
		end
	end
	-- Empty ref1 keeps git_diff from defaulting to HEAD/HEAD^ when comparing the index.
	picker.git_diff({
		cwd = root,
		ref1 = sha,
		prompt = "Repo diff> ",
		file_icons = false,
		git_icons = false,
		cmd = "git -c core.quotePath=false --no-pager diff --name-only {ref1} --",
		preview = "git --literal-pathspecs --no-pager diff --color=always {ref1} -- {}",
		actions = { ["ctrl-d"] = false, ["ctrl-q"] = false },
	})
end

vim.keymap.set("n", "<leader>hD", pick_base, { desc = "Choose Git base for repository" })
vim.keymap.set("n", "<leader>hd", repo_diff, { desc = "Diff whole repository against Git base" })

gs.setup({
	signs = signs,
	signs_staged = signs,
	attach_to_untracked = true,
	on_attach = function(buf)
		local root = git_root(buf)
		if root and bases[root] then
			vim.schedule(function()
				if vim.api.nvim_buf_is_loaded(buf) and git_root(buf) == root then
					apply_base(buf, bases[root])
				end
			end)
		end
		local function map(mode, lhs, rhs, desc)
			vim.keymap.set(mode, lhs, rhs, { buffer = buf, desc = desc })
		end
		for key, direction in pairs({ ["]c"] = "next", ["[c"] = "prev" }) do
			map("n", key, function()
				if vim.wo.diff then
					return vim.cmd.normal({ vim.v.count1 .. key, bang = true })
				end
				gs.nav_hunk(direction)
			end, direction == "next" and "Next hunk" or "Previous hunk")
		end
		map("n", "<leader>hs", gs.stage_hunk, "Stage hunk")
		map("n", "<leader>hu", gs.undo_stage_hunk, "Undo stage hunk")
		map("n", "<leader>hr", gs.reset_hunk, "Reset hunk")
		map("n", "<leader>hS", gs.stage_buffer, "Stage buffer")
		map("n", "<leader>hR", gs.reset_buffer, "Reset buffer")
		map("n", "<leader>hp", gs.preview_hunk, "Preview hunk")
		map("n", "<leader>hf", diff, "Diff current file against Git base")
		map("n", "<leader>hb", function()
			gs.blame_line({ full = true })
		end, "Blame line")
		map("n", "<leader>hB", gs.toggle_current_line_blame, "Toggle line blame")
		for key, action in pairs({ hs = "stage", hr = "reset" }) do
			map("x", "<leader>" .. key, function()
				gs[action .. "_hunk"]({ vim.fn.line("."), vim.fn.line("v") })
			end, action == "stage" and "Stage selection" or "Reset selection")
		end
		map({ "o", "x" }, "ih", gs.select_hunk, "Select hunk")
	end,
})
