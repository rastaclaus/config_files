vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0

-- First: it has to be on before anything prints, so early messages use it.
require("ui2")
require("options")
require("treesitter")
require("keymap")
require("navigation")
require("autocmd")
require("format")
require("lsp_config")
require("theme").start()
-- After the colorscheme: the mode badge copies colors from it.
require("statusline").setup()
-- Optional layer (vim.pack): picker maps override the native ones last.
require("plugins")
