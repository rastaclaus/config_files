-- Тема Neovim следует за ~/.local/state/dotfiles/background-mode.
--
-- Раньше уже запущенные Neovim переключал внешний nvim-ctrl из
-- wayland/theme-sync, но он требует сокета (`--listen`/serverstart), а бинарник
-- nvim-ctrl в репозитории нигде не устанавливался — ветка молча не работала.
-- Поэтому watcher живёт внутри Neovim: следим за каталогом state (а не за
-- файлом: так переживаем атомарную замену/rename) и обновляем background.
--
-- Палитра — gruvbox (contrast medium), как у kitty, foot, fish, tmux и helix.
-- Встроенный retrobox остаётся fallback'ом: это тоже порт gruvbox, но он всегда
-- есть в Neovim, поэтому конфиг работает без плагинов (NVIM_NO_PLUGINS,
-- офлайн-машина, самый первый запуск до установки gruvbox.nvim).
local M = {}

local preferred = "gruvbox"
local fallback = "retrobox"

local scheme = fallback
local dir = vim.fn.expand("~/.local/state/dotfiles")
local file = dir .. "/background-mode"
local debounce_ms = 80

-- vim.pack uses diagnostic and diff groups whose default colors are hard to
-- read on light retrobox. Remap them only in the confirmation window.
local pack_colors = {
	Added = "#386100",
	Removed = "#9d0006",
	DiagnosticError = "#9d0006",
	DiagnosticWarn = "#8f5200",
	DiagnosticInfo = "#005f87",
	DiagnosticHint = "#62564c",
}

-- gruvbox красит комментарии тёплым серо-коричневым (#928374), и на глаз он
-- уходит в коричневый. Нейтральный серый читается спокойнее и не спорит с
-- палитрой; значения подобраны под контраст фона, курсив gruvbox сохраняет.
local comment_colors = {
	dark = "#a3a3a3",
	light = "#6e6e6e",
}

-- Докстринги — аквамарин gruvbox (в обычной палитре это @string, хаки-зелёный,
-- как у всех строк). Отдельный capture приходит из queries/python.
local docstring_colors = {
	dark = "#8ec07c",
	light = "#427b58",
}

local function setup_pack_highlights()
	local remap = {}
	for group in pairs(pack_colors) do
		remap[group] = "PackReview" .. group
	end
	vim.api.nvim_create_autocmd("FileType", {
		pattern = "nvim-pack",
		callback = function()
			vim.opt_local.winhighlight:append(remap)
		end,
	})
	vim.api.nvim_create_autocmd("ColorScheme", {
		callback = function()
			-- Правки нужны только светлому retrobox: у gruvbox эти группы
			-- читаемы в обеих палитрах без переопределений.
			local light_fallback = scheme == fallback and vim.o.background == "light"
			for group, color in pairs(pack_colors) do
				vim.api.nvim_set_hl(0, remap[group], light_fallback and { fg = color } or { link = group })
			end
		end,
	})
end

local function setup_diff_highlights()
	vim.api.nvim_create_autocmd("ColorScheme", {
		callback = function()
			if scheme ~= fallback or vim.o.background ~= "light" then
				return
			end
			-- Warm line backgrounds leave syntax colors intact. Stronger accents
			-- distinguish the actual edits within a line.
			local groups = {
				DiffAdd = { bg = "#d3dfa9" },
				DiffChange = { bg = "#ead4a0" },
				DiffDelete = { bg = "#e4bd95", fg = "#523421" },
				DiffText = { bg = "#c98e59", fg = "#29180b", bold = true },
				DiffTextAdd = { bg = "#a8be72", fg = "#20290e", bold = true },
				GitSignsAddPreview = { link = "DiffAdd" },
				GitSignsDeletePreview = { link = "DiffDelete" },
				GitSignsAddInline = { link = "DiffTextAdd" },
				GitSignsChangeInline = { link = "DiffText" },
				GitSignsDeleteInline = { link = "DiffText" },
			}
			for group, hl in pairs(groups) do
				vim.api.nvim_set_hl(0, group, hl)
			end
		end,
	})
end

-- getcompletion() видит и встроенные схемы, и плагины из runtimepath.
local function available(name)
	for _, color in ipairs(vim.fn.getcompletion("", "color")) do
		if color == name then
			return true
		end
	end
	return false
end

local function activate(name)
	if name == preferred then
		local ok, gruvbox = pcall(require, "gruvbox")
		local opts = {
			-- contrast пустой = medium: ровно та палитра, что в терминалах.
			contrast = "",
			overrides = {
				Comment = { fg = comment_colors[vim.o.background] or comment_colors.dark },
				["@string.documentation"] = {
					fg = docstring_colors[vim.o.background] or docstring_colors.dark,
				},
				-- ty отдаёт докстринги ещё и как semantic token: modifier
				-- documentation побеждает treesitter по priority (125-127 против
				-- 105), поэтому красим и группы LSP, иначе цвет останется от
				-- @lsp.type.string -> @string.
				["@lsp.typemod.string.documentation"] = {
					fg = docstring_colors[vim.o.background] or docstring_colors.dark,
				},
				["@lsp.typemod.string.documentation.python"] = {
					fg = docstring_colors[vim.o.background] or docstring_colors.dark,
				},
			},
		}
		-- setup() обязан идти до colorscheme, иначе возьмутся дефолты.
		if not ok or not pcall(gruvbox.setup, opts) then
			return false
		end
	end
	return pcall(vim.cmd.colorscheme, name)
end

local function reload()
	if scheme == preferred and activate(preferred) then
		return
	end
	scheme = fallback
	pcall(activate, fallback)
end

local function read_mode()
	local f = io.open(file, "r")
	if not f then
		return nil
	end
	local mode = (f:read("*l") or ""):gsub("%s", "")
	f:close()
	return (mode == "dark" or mode == "light") and mode or nil
end

function M.apply(mode)
	if not mode or vim.o.background == mode then
		return
	end
	vim.o.background = mode
	-- Neovim сам перечитывает текущую схему при смене 'background', но явный
	-- source не даёт зависеть от этого: colors/gruvbox.lua читает &background
	-- при каждом запуске.
	reload()
end

-- vim.pack скачивает gruvbox.nvim уже после theme.start(), поэтому на самом
-- первом запуске плагин появляется только к этому моменту. Переключаемся без
-- перезапуска; в следующих сессиях theme.start() увидит схему сам.
function M.refresh()
	if scheme == preferred or not available(preferred) then
		return
	end
	scheme = preferred
	reload()
end

function M.start()
	if M.started then
		return
	end
	M.started = true

	setup_pack_highlights()
	setup_diff_highlights()
	if available(preferred) then
		scheme = preferred
	end
	M.apply(read_mode())
	reload()

	local uv = vim.uv
	M.timer = uv.new_timer()

	local function kick()
		-- За одно переключение темы в каталоге меняется несколько файлов,
		-- поэтому склеиваем события.
		M.timer:start(debounce_ms, 0, vim.schedule_wrap(function()
			M.apply(read_mode())
		end))
	end

	M.handle = uv.new_fs_event()
	local ok, started = pcall(uv.fs_event_start, M.handle, dir, {}, kick)
	if not ok or not started then
		-- ФС без inotify (или watch на каталог не удался): опрашиваем файл.
		M.handle:close()
		M.handle = nil
		M.poll = uv.new_fs_poll()
		pcall(uv.fs_poll_start, M.poll, kick, file, 1000)
	end

	vim.api.nvim_create_autocmd("VimLeavePre", {
		once = true,
		callback = function()
			if M.handle then
				pcall(M.handle.stop, M.handle)
				pcall(M.handle.close, M.handle)
				M.handle = nil
			end
			if M.poll then
				pcall(M.poll.stop, M.poll)
				pcall(M.poll.close, M.poll)
				M.poll = nil
			end
			if M.timer then
				pcall(M.timer.stop, M.timer)
				pcall(M.timer.close, M.timer)
				M.timer = nil
			end
		end,
	})
end

return M
