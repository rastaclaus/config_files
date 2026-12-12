-- Arch ships grammar shared objects outside Neovim's runtime and some
-- grammars also ship upstream queries in a separate directory.
local ts = vim.treesitter
local query_runtime = "/usr/share/tree-sitter"
if vim.fn.isdirectory(query_runtime .. "/queries") == 1 then
	vim.opt.runtimepath:prepend(query_runtime)
end

for _, lang in ipairs({ "bash", "javascript", "python", "rust", "yaml" }) do
	local path = "/usr/lib/tree_sitter/" .. lang .. ".so"
	if vim.uv.fs_stat(path) then
		pcall(ts.language.add, lang, { path = path })
	end
end

ts.language.register("bash", "sh")
ts.language.register("javascript", "javascriptreact")

local group = vim.api.nvim_create_augroup("NativeTreesitter", { clear = true })
local function apply_folds(win, buf)
	local use_ts = vim.b[buf].native_ts_folds and not vim.b[buf].bigfile
	local opts = vim.wo[win][0]
	if use_ts then
		opts.foldexpr = "v:lua.vim.treesitter.foldexpr()"
		opts.foldmethod = "expr"
	elseif opts.foldexpr == "v:lua.vim.treesitter.foldexpr()" and opts.foldmethod == "expr" then
		opts.foldmethod = "manual"
	end
end

vim.api.nvim_create_autocmd("FileType", {
	group = group,
	callback = function(args)
		local buf = args.buf
		if vim.bo[buf].buftype ~= "" or vim.b[buf].bigfile then
			return
		end
		local lang = ts.language.get_lang(vim.bo[buf].filetype)
		if not lang then
			return
		end
		local ok, highlights = pcall(ts.query.get, lang, "highlights")
		if ok and highlights and not ts.highlighter.active[buf] then
			pcall(ts.start, buf, lang)
		end
		local has_folds, folds = pcall(ts.query.get, lang, "folds")
		vim.b[buf].native_ts_folds = has_folds and folds ~= nil
		for _, win in ipairs(vim.fn.win_findbuf(buf)) do
			apply_folds(win, buf)
		end
	end,
})

vim.api.nvim_create_autocmd("BufWinEnter", {
	group = group,
	callback = function(args)
		apply_folds(0, args.buf)
	end,
})
