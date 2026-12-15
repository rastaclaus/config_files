local gs = require("gitsigns")
local gitbase = require("gitbase")
local signs = {
	add = { text = "┃" }, change = { text = "┃" }, delete = { text = "_" },
	topdelete = { text = "‾" }, changedelete = { text = "~" }, untracked = { text = "┆" },
}

gs.setup({
	signs = signs,
	signs_staged = signs,
	attach_to_untracked = true,
	on_attach = function(buf)
		gitbase.apply_stored(buf)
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
