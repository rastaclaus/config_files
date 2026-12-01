local gs = require("gitsigns")
local signs = {
	add = { text = "┃" }, change = { text = "┃" }, delete = { text = "_" },
	topdelete = { text = "‾" }, changedelete = { text = "~" }, untracked = { text = "┆" },
}

local function diff()
	gs.diffthis(nil, { vertical = true })
end

local function pick_base(buf)
	local win = vim.api.nvim_get_current_win()
	local root = (vim.b[buf].gitsigns_status_dict or {}).root
	if not root then
		return
	end
	if vim.fn.executable("fzf") == 0 then
		vim.notify("Git base picker requires fzf", vim.log.levels.WARN)
		return
	end
	local index = "[index]"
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
	require("plugins.picker").get().fzf_exec(refs, {
		prompt = "Git base> ",
		actions = {
			enter = function(selected)
				local ref = revisions[selected[1]] or selected[1]
				if not ref or not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then
					return
				end
				vim.api.nvim_win_call(win, function()
					gs.change_base(ref ~= index and ref or nil, false, function(err)
						if err then
							vim.notify(tostring(err), vim.log.levels.ERROR)
						elseif vim.api.nvim_get_current_win() == win and vim.api.nvim_get_current_buf() == buf then
							diff()
						end
					end)
				end)
			end,
		},
	})
end

gs.setup({
	signs = signs,
	signs_staged = signs,
	attach_to_untracked = true,
	on_attach = function(buf)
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
		map("n", "<leader>hd", diff, "Diff against current Git base")
		map("n", "<leader>hD", function()
			pick_base(buf)
		end, "Choose Git base and open diff")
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
