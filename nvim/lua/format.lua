local api = vim.api

local prettier_ext = {
	javascript = "js",
	typescript = "ts",
	javascriptreact = "jsx",
	typescriptreact = "tsx",
	svelte = "svelte",
	css = "css",
	html = "html",
	yaml = "yaml",
	markdown = "md",
	graphql = "graphql",
}

local function prettier_root(dir)
	return vim.fs.root(dir, function(name, path)
		if name == ".prettierrc" or name:match("^%.prettierrc%.") or name:match("^prettier%.config%.") then
			return true
		end
		if name == "package.json" then
			local file = io.open(vim.fs.joinpath(path, name), "r")
			if file then
				local content = file:read("*a")
				file:close()
				local ok, config = pcall(vim.json.decode, content)
				return ok and type(config) == "table" and config.prettier ~= nil
			end
		end
		return false
	end)
end

local function rust_edition(dir)
	for _, path in ipairs(vim.fs.find("Cargo.toml", { path = dir, upward = true, limit = math.huge })) do
		local file = io.open(path, "r")
		if file then
			local edition
			for line in file:lines() do
				edition = line:match([=[^%s*edition%s*=%s*["'](%d+)["']]=])
				if
					edition
					or line:match("^%s*edition%s*=%s*{%s*workspace%s*=%s*true")
					or line:match("^%s*edition%.workspace%s*=%s*true")
				then
					break
				end
			end
			file:close()
			if edition then
				return edition
			end
		end
	end
	return "2021"
end

local function selection(lines)
	local mode = api.nvim_get_mode().mode
	if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
		return
	end
	local bounds = vim.fn.getregionpos(vim.fn.getpos("v"), vim.fn.getpos("."), {
		type = mode,
		eol = true,
		bounds = true,
	})[1]
	if not bounds then
		return
	end
	local first, last = bounds[1], bounds[2]
	local start_line, end_line = lines[first[2]], lines[last[2]]
	local start_col, end_col = 0, #end_line
	if mode == "v" then
		start_col = math.max(0, math.min(first[3] - 1, #start_line))
		-- The inclusive Visual end is a byte position; round up to the next character.
		end_col = vim.str_byteindex(end_line, "utf-32", vim.str_utfindex(end_line, "utf-32", last[3], false))
	end
	return { first = first[2], last = last[2], start_col = start_col, end_col = end_col, block = mode == "\22" }
end

local function command(buf, lines, range, input)
	local bo = vim.bo[buf]
	local ft = bo.filetype
	local filename = bo.buftype == "" and api.nvim_buf_get_name(buf) or ""
	if filename == "" then
		local ext = prettier_ext[ft] or ({ python = "py", rust = "rs", bash = "sh" })[ft] or ft
		filename = vim.fs.joinpath(vim.fn.getcwd(), "untitled." .. ext)
	end
	local dir = vim.fs.dirname(filename)
	local shiftwidth = bo.shiftwidth == 0 and bo.tabstop or bo.shiftwidth
	local start_byte, end_byte, first, last, start_col, end_col
	if range and not range.block then
		first, last, start_col, end_col = range.first, range.last, range.start_col, range.end_col
		start_byte = api.nvim_buf_get_offset(buf, first - 1) + start_col
		end_byte = api.nvim_buf_get_offset(buf, last - 1) + end_col
	end

	if prettier_ext[ft] then
		local executable = "prettier"
		for _, parent in ipairs(vim.fs.find("node_modules", { path = dir, upward = true, limit = math.huge })) do
			local candidate = vim.fs.joinpath(parent, ".bin", "prettier")
			if vim.fn.executable(candidate) == 1 then
				executable = candidate
				break
			end
		end
		local argv = { executable, "--stdin-filepath", filename }
		if first then
			argv[#argv + 1] = "--range-start=" .. vim.str_utfindex(input, "utf-16", start_byte)
			argv[#argv + 1] = "--range-end=" .. vim.str_utfindex(input, "utf-16", end_byte)
		end
		return argv, prettier_root(dir), first ~= nil
	elseif ft == "json" then
		return { "jq", "--indent", tostring(math.min(7, shiftwidth)), "." }
	elseif ft == "lua" then
		local argv = { "stylua", "--search-parent-directories", "--stdin-filepath", filename }
		if first then
			vim.list_extend(argv, { "--range-start", tostring(start_byte), "--range-end", tostring(end_byte) })
		else
			argv[#argv + 1] = "--respect-ignores"
		end
		argv[#argv + 1] = "-"
		return argv, vim.fs.root(dir, { ".stylua.toml", "stylua.toml" }), first ~= nil
	elseif ft == "python" then
		local argv = { "ruff", "format", "--force-exclude" }
		if first then
			local start_char = vim.str_utfindex(lines[first], "utf-32", start_col) + 1
			local end_char = vim.str_utfindex(lines[last], "utf-32", end_col) + 1
			vim.list_extend(argv, { "--range", ("%d:%d-%d:%d"):format(first, start_char, last, end_char) })
		end
		vim.list_extend(argv, { "--stdin-filename", filename, "-" })
		return argv, vim.fs.root(dir, { "pyproject.toml", "ruff.toml", ".ruff.toml" }), first ~= nil
	elseif ft == "go" then
		return { "gofmt" }
	elseif ft == "rust" then
		return { "rustfmt", "--emit=stdout", "--edition=" .. rust_edition(dir) },
			vim.fs.root(dir, { "rustfmt.toml", ".rustfmt.toml" })
	elseif ft == "toml" then
		if vim.fs.basename(filename) == "pyproject.toml" then
			return { "pyproject-fmt", "-" }, vim.fs.root(dir, "pyproject.toml")
		end
		return { "tombi", "format", "--stdin-filename", filename, "-" }
	elseif ft == "sh" or ft == "bash" then
		local argv = { "shfmt", "-filename", filename }
		if bo.expandtab and not vim.fs.root(dir, ".editorconfig") then
			vim.list_extend(argv, { "-i", tostring(shiftwidth) })
		end
		return argv
	end
end

local function apply_diff(buf, before, after, range)
	local diff = vim.text.diff or vim.diff
	local hunks = diff(table.concat(before, "\n") .. "\n", table.concat(after, "\n") .. "\n", {
		result_type = "indices",
		algorithm = "histogram",
		linematch = 60,
	})
	local view = vim.fn.winsaveview()
	local edited = false
	for i = #hunks, 1, -1 do
		local old_start, old_count, new_start, new_count = unpack(hunks[i])
		local start_row = old_count == 0 and old_start or old_start - 1
		local end_row = start_row + old_count
		if range and old_count > 0 and old_count == new_count then
			-- For aligned replacements, keep unrelated lines in the same hunk unchanged.
			local skip = math.max(0, range.first - 1 - start_row)
			start_row = start_row + skip
			end_row = math.min(end_row, range.last)
			new_start = new_start + skip
			new_count = end_row - start_row
		end
		if
			not range
			or (old_count == 0 and start_row >= range.first - 1 and start_row <= range.last)
			or (start_row < end_row and start_row < range.last and end_row >= range.first)
		then
			local replacement = {}
			for row = new_start, new_start + new_count - 1 do
				replacement[#replacement + 1] = after[row]
			end
			if edited then
				pcall(vim.cmd.undojoin)
			end
			api.nvim_buf_set_lines(buf, start_row, end_row, false, replacement)
			edited = true
		end
	end
	if edited then
		vim.fn.winrestview(view)
	end
end

local function format()
	local buf = api.nvim_get_current_buf()
	if not vim.bo[buf].modifiable then
		return
	end
	local changedtick = api.nvim_buf_get_changedtick(buf)
	local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
	local range = selection(lines)
	local input = table.concat(lines, "\n") .. (vim.bo[buf].endofline and "\n" or "")
	local argv, cwd, native_range = command(buf, lines, range, input)
	if not argv then
		vim.notify("No formatter for " .. vim.bo[buf].filetype, vim.log.levels.WARN)
		return
	end
	local executable = vim.fn.exepath(argv[1])
	if executable == "" then
		vim.notify(argv[1] .. " is not available", vim.log.levels.WARN)
		return
	end
	local name = argv[1]
	argv[1] = executable
	local ok, result = pcall(function()
		return vim.system(argv, { cwd = cwd, stdin = input, text = true, timeout = 1000 }):wait()
	end)
	if not ok then
		vim.notify(name .. ": " .. tostring(result), vim.log.levels.ERROR)
		return
	end
	local output = result.stdout or ""
	local pyproject_changed = name == "pyproject-fmt" and result.code == 1 and output:find("%S")
	if result.code ~= 0 and not pyproject_changed then
		local detail = vim.trim(result.stderr or "")
		if detail == "" then
			detail = result.code == 124 and "timed out" or "exit code " .. result.code
		end
		vim.notify(name .. ": " .. detail, vim.log.levels.ERROR)
		return
	end
	if api.nvim_get_current_buf() ~= buf or api.nvim_buf_get_changedtick(buf) ~= changedtick then
		return
	end
	-- Some formatters return no stdout for excluded files.
	if output:find("%S") or not input:find("%S") then
		apply_diff(buf, lines, vim.split(output:gsub("\n$", ""), "\n", { plain = true }), not native_range and range)
	end
end

vim.keymap.set("n", "<leader>lf", format, { desc = "Format Buffer" })
vim.keymap.set("x", "<leader>f", format, { desc = "Format Selection" })
