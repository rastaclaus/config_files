vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0

require("options")
require("treesitter")
require("keymap")
require("navigation")
require("autocmd")
require("format")
require("lsp_config")
require("theme").start()
