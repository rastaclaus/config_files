vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0

-- First: it has to be on before anything prints, so early messages use it.
local ui2 = require("ui2")
require("options")
require("treesitter")
require("keymap")
require("navigation")
require("autocmd")
require("lsp_config")
require("theme").start()
require("statusline").setup(ui2.enabled)
require("plugins")
-- После vim.pack: на первом запуске gruvbox мог ещё не существовать.
require("theme").refresh()
