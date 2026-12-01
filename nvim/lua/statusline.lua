-- Индикатор режима для статуслайна. При 'cmdheight'=0 (см. options.lua) у
-- сообщений нет своей строки: ui2 рисует строку команд поверх буфера только
-- пока она нужна, поэтому встроенный showmode ("-- INSERT --") показывать
-- негде. Здесь режим переезжает в левый край статуслайна.
local M = {}

local labels = {
	n = "NORMAL",
	no = "OP",
	i = "INSERT",
	ic = "INSERT",
	ix = "INSERT",
	R = "REPLACE",
	Rc = "REPLACE",
	Rx = "REPLACE",
	Rv = "V-REPL",
	Rvc = "V-REPL",
	Rvx = "V-REPL",
	v = "VISUAL",
	V = "V-LINE",
	["\22"] = "V-BLOCK",
	s = "SELECT",
	S = "S-LINE",
	["\19"] = "S-BLOCK",
	c = "COMMAND",
	cv = "EX",
	t = "TERM",
	["!"] = "SHELL",
	r = "PROMPT",
	rm = "MORE",
}

-- Бейдж красится группами самой темы, а не выдуманными цветами: так он сам
-- следует за переключением light/dark в theme.lua.
local palette = {
	NORMAL = "StatusLine",
	OP = "StatusLine",
	INSERT = "DiffAdd",
	REPLACE = "DiffDelete",
	["V-REPL"] = "DiffDelete",
	VISUAL = "Visual",
	["V-LINE"] = "Visual",
	["V-BLOCK"] = "Visual",
	SELECT = "Visual",
	["S-LINE"] = "Visual",
	["S-BLOCK"] = "Visual",
	COMMAND = "DiffChange",
	EX = "DiffChange",
	PROMPT = "DiffChange",
	MORE = "DiffChange",
	TERM = "StatusLineNC",
	SHELL = "StatusLineNC",
}

local function group_name(label)
	return "Mode" .. label:gsub("%-", "")
end

local function define()
	for label, source in pairs(palette) do
		local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = source })
		if ok and hl then
			hl.default = nil
			vim.api.nvim_set_hl(0, group_name(label), hl)
		end
	end
end

local function badge()
	-- "niI" (вставка через <C-o>) и подобные — это режим после "ni".
	local mode = vim.api.nvim_get_mode().mode:gsub("^ni", "")
	local label = labels[mode] or mode:upper()
	local group = palette[label] and group_name(label) or "StatusLine"
	return ("%%#%s# %-7s %%*"):format(group, label)
end

local function apply()
	vim.o.statusline = table.concat({
		badge(),
		"%<",
		"%f%h%m%r%w",
		"%=",
		"%-14.(%l,%c%V%) %P",
	})
end

function M.setup()
	define()
	apply()

	local group = vim.api.nvim_create_augroup("Statusline", { clear = true })
	vim.api.nvim_create_autocmd("ModeChanged", { group = group, callback = apply })
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = group,
		callback = function()
			define()
			apply()
		end,
	})
end

return M
