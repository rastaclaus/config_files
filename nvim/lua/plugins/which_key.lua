require("which-key").setup({})

require("which-key").add({
	{ "<leader>b", group = "Buffers" },
	{ "<leader>f", group = "Find", mode = "n" },
	{ "<leader>g", group = "Git" },
	{ "<leader>h", group = "Hunks" },
	{ "<leader>l", group = "LSP / Format" },
	{ "<leader>p", group = "Paths" },
	{ "<leader>r", group = "Config" },
	{ "<leader>s", group = "Splits" },
	{ "<leader>t", group = "Tabs / Terminal" },
	{ "<leader>v", group = "Review" },
})

vim.keymap.set("n", "<leader>hk", function()
    require("which-key").show()
end, {desc = "Show keymaps"})

vim.keymap.set("n", "<leader>?", function()
    require("which-key").show({global=false})
end, {desc = "Show local buffer keymaps"})
