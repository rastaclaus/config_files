local map = function(lhs, rhs, desc)
	vim.keymap.set("n", lhs, rhs, { desc = desc })
end

local project_markers = { ".git", { "Cargo.toml", "go.mod", "package.json", "pyproject.toml", "Makefile" } }
local function project_root()
	local cwd = vim.fn.getcwd()
	local name = vim.api.nvim_buf_get_name(0)
	local is_file = vim.bo.buftype == "" and vim.bo.filetype ~= "directory"
		and name ~= "" and not name:match("^%a[%w+.-]*://")

	-- Respect an explicit workspace on regular buffers. The built-in dir browser
	-- sets :bcd itself, so use its directory as the starting point, not the root.
	if vim.bo.filetype ~= "directory" and vim.fn.haslocaldir(-1, -1, 0) == 1 then
		return cwd
	end
	local start = is_file and vim.fs.dirname(name) or cwd
	local root = vim.fs.root(start, project_markers)
	if root then
		return root
	end
	-- Do not scan an entire home directory or filesystem for a standalone file.
	if cwd ~= vim.uv.os_homedir() and cwd ~= vim.fs.dirname(cwd) and vim.fs.relpath(cwd, start) then
		return cwd
	end
	return start
end

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.INFO)
end

local function open_quickfix()
	local width = math.max(1, math.floor(vim.o.columns / 2))
	if vim.fn.getqflist({ winid = 0 }).winid == 0 then
		vim.cmd("botright vertical copen " .. width)
	else
		vim.cmd.copen()
		vim.cmd("wincmd L")
		vim.cmd("vertical resize " .. width)
	end
end

local file_index
local file_job
local group = vim.api.nvim_create_augroup("NativeNavigation", { clear = true })
local file_command = "ProjectFile"
local file_generation = 0

-- Reuse the index while typing, but rescan on the next prompt so changes made
-- outside this Neovim instance (including to ignore rules) are picked up.
vim.api.nvim_create_autocmd("CmdlineEnter", {
	group = group,
	pattern = ":",
	callback = function()
		file_generation = file_generation + 1
	end,
})

local function is_file_prompt()
	return vim.fn.getcmdtype() == ":" and vim.fn.getcmdline():match("^%s*" .. file_command .. "%s") ~= nil
end

local function refresh_files(root)
	local generation = file_generation
	if file_job then
		if file_job.root == root and file_job.generation == generation then
			return
		end
		pcall(file_job.process.kill, file_job.process, 15)
		file_job = nil
	end
	local function publish(files)
		table.sort(files)
		file_index = { root = root, generation = generation, files = files }
	end
	if vim.fn.executable("rg") == 0 then
		-- Without ripgrep, keep the normal file-name completion available via :edit.
		publish({})
		notify("Project file index requires ripgrep (rg). Use :edit with filename completion instead.", vim.log.levels.WARN)
		return
	end
	local job = { root = root, generation = generation }
	local ok, process = pcall(vim.system, {
		"rg", "--no-config", "--files", "--null", "--hidden", "-g", "!.git", ".",
	}, { cwd = root }, vim.schedule_wrap(function(result)
		if file_job ~= job then
			return
		end
		file_job = nil
		if generation ~= file_generation then
			return
		end
		if result.code ~= 0 and result.code ~= 1 then
			notify("Could not index project files: " .. vim.trim(result.stderr or ""), vim.log.levels.WARN)
			return
		end
		local files = {}
		-- NUL separates unusual names. The command line itself is single-line.
		for file in (result.stdout or ""):gmatch("([^%z]+)%z") do
			if not file:find("[\r\n]") then
				files[#files + 1] = file:gsub("^%./", "")
			end
		end
		publish(files)
		if is_file_prompt() and project_root() == root then
			vim.fn.wildtrigger()
		end
	end))
	if ok then
		job.process = process
		file_job = job
	else
		notify("Could not start rg: " .. tostring(process), vim.log.levels.ERROR)
	end
end

local function has_file_index(root)
	return file_index and file_index.root == root and file_index.generation == file_generation
end

local function fuzzy_files(root, query, limit)
	if not has_file_index(root) then
		return {}
	elseif query == "" then
		return vim.list_slice(file_index.files, 1, limit)
	end
	return vim.fn.matchfuzzy(file_index.files, query, { limit = limit })
end

vim.api.nvim_create_user_command(file_command, function(args)
	local root = project_root()
	local file = vim.fs.joinpath(root, args.args)
	local stat = vim.uv.fs_stat(file)
	if not stat or stat.type ~= "file" then
		local matches = fuzzy_files(root, args.args, 2)
		if #matches ~= 1 then
			notify(#matches == 0 and "No project file: " .. args.args or "Select a file from the completion menu",
				vim.log.levels.WARN)
			return
		end
		file = vim.fs.joinpath(root, matches[1])
		stat = vim.uv.fs_stat(file)
		if not stat or stat.type ~= "file" then
			notify("Project file no longer exists: " .. matches[1], vim.log.levels.WARN)
			return
		end
	end
	vim.api.nvim_cmd({ cmd = "edit", args = { file }, magic = { file = false, bar = false } }, {})
end, {
	nargs = "_",
	complete = function(query)
		local root = project_root()
		if not has_file_index(root) then
			refresh_files(root)
		end
		return fuzzy_files(root, query, 100)
	end,
	desc = "Find a file relative to the project root",
})

local grep_job
local grep_id = 0
local function rg_value(value)
	return value.text or vim.base64.decode(value.bytes)
end

local function grep_items(root, stdout, limit)
	local items = {}
	for line in stdout:gmatch("[^\n]+") do
		local event = vim.json.decode(line)
		if event.type == "match" then
			local data = event.data
			local filename = vim.fs.joinpath(root, (rg_value(data.path):gsub("^%./", "")))
			local text = rg_value(data.lines):gsub("\r?\n$", "")
			for _, match in ipairs(data.submatches) do
				if #items == limit then
					return items, true
				end
				items[#items + 1] = { filename = filename, text = text, lnum = data.line_number, col = match.start + 1 }
			end
		end
	end
	return items, false
end

local function grep_project(pattern, root)
	if vim.fn.executable("rg") == 0 then
		notify("Project grep requires ripgrep (rg)", vim.log.levels.WARN)
		return
	end

	grep_id = grep_id + 1
	local id = grep_id
	if grep_job then
		pcall(grep_job.kill, grep_job, 15)
		grep_job = nil
	end
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_get_current_buf()
	-- Pass the regex as an argv element, and use JSON for paths, byte offsets
	-- and non-UTF-8 data rather than trying to split colon-delimited output.
	local ok, process = pcall(vim.system, {
		"rg", "--no-config", "--json", "--smart-case", "--hidden", "-g", "!.git", "-e", pattern, "--", ".",
	}, { cwd = root }, vim.schedule_wrap(function(result)
		if id ~= grep_id then
			return
		end
		grep_job = nil
		if result.code == 1 then
			notify("No project matches for " .. pattern)
			return
		elseif result.code ~= 0 then
			local err = vim.trim(result.stderr or "")
			notify(err ~= "" and err or ("ripgrep exited with code %d"):format(result.code), vim.log.levels.ERROR)
			return
		end

		local limit = 10000
		local parsed, items, truncated = pcall(grep_items, root, result.stdout or "", limit)
		if not parsed then
			notify("Could not read ripgrep results: " .. tostring(items), vim.log.levels.ERROR)
			return
		end
		if #items == 0 then
			return
		end
		local suffix = truncated and (" (first %d matches)"):format(limit) or ""
		local list = { nr = "$", title = ("Grep %s: %s%s"):format(root, pattern, suffix), items = items }
		if vim.fn.setqflist({}, " ", list) ~= 0 then
			notify("Could not populate quickfix", vim.log.levels.ERROR)
			return
		end
		if vim.api.nvim_get_current_win() == win and vim.api.nvim_get_current_buf() == buf
			and vim.api.nvim_get_mode().mode == "n" then
			open_quickfix()
		else
			notify(("Project grep: %d matches%s in quickfix"):format(#items, suffix))
		end
	end))
	if ok then
		grep_job = process
	else
		notify("Could not start rg: " .. tostring(process), vim.log.levels.ERROR)
	end
end

vim.api.nvim_create_user_command("GrepProject", function(args)
	local root = project_root()
	if args.args ~= "" then
		grep_project(args.args, root)
	else
		vim.ui.input({ prompt = "Grep " .. root .. ": ", scope = "project" }, function(pattern)
			if pattern and pattern ~= "" then
				grep_project(pattern, root)
			end
		end)
	end
end, { nargs = "?", desc = "Search the project with ripgrep into quickfix" })

-- Native fallback for <leader>ff: the cmdline index, or plain :edit without rg.
local function find_file()
	if vim.fn.executable("rg") == 0 then
		vim.api.nvim_feedkeys(vim.keycode(":edit <C-z>"), "in", false)
		return
	end
	vim.api.nvim_feedkeys(vim.keycode(":" .. file_command .. " <C-z>"), "in", false)
end

map("<leader>ff", find_file, "Find project file")
for _, lhs in ipairs({ "<leader>fg", "<leader>fG" }) do
	map(lhs, "<Cmd>GrepProject<CR>", "Grep project into quickfix")
end
map("<leader>fb", ":buffer <C-z>", "Find buffer")
map("<leader>fqq", function()
	vim.diagnostic.setloclist({ title = "Buffer diagnostics" })
end, "Find buffer diagnostics in location list")
map("<leader>fqw", function()
	vim.diagnostic.setqflist({ title = "Workspace diagnostics" })
	if vim.fn.getqflist({ winid = 0 }).winid ~= 0 then
		open_quickfix()
	end
end, "Find workspace diagnostics in quickfix")
map("<leader>fqc", function()
	local list = vim.fn.getqflist({ winid = 0, size = 0 })
	if list.winid ~= 0 then
		vim.cmd.cclose()
	elseif list.size > 0 then
		open_quickfix()
	else
		notify("Quickfix list is empty")
	end
end, "Toggle quickfix list")
map("<leader>fql", function()
	local list = vim.fn.getloclist(0, { winid = 0, size = 0 })
	if list.winid ~= 0 then
		vim.cmd.lclose()
	elseif list.size > 0 then
		vim.cmd.lopen()
	else
		notify("Location list is empty")
	end
end, "Toggle window location list")

vim.api.nvim_create_autocmd("FileType", {
	group = group,
	pattern = "qf",
	callback = function(event)
		vim.keymap.set("n", "q", "<Cmd>close<CR>", { buf = event.buf, desc = "Close result list" })
	end,
})

-- Native : completion accepts a path with <C-y> without executing the command.
vim.keymap.set("c", "<C-x><C-f>", function()
	return vim.fn.getcmdtype() == ":" and "<C-z>" or "<C-f>"
end, { expr = true, desc = "Complete a file path in the command line" })

-- Keep builtin gd/gD when no attached client handles the corresponding request.
for _, jump in ipairs({ { "gd", "definition" }, { "gD", "declaration" } }) do
	local lhs, method = unpack(jump)
	map(lhs, function()
		if #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/" .. method }) > 0 then
			vim.lsp.buf[method]()
		else
			vim.cmd.normal({ vim.v.count1 .. lhs, bang = true })
		end
	end, "LSP " .. method .. " (or local search)")
end

-- Exported for the optional plugin layer: it reuses the same project root and
-- falls back to these implementations when fzf-lua is unavailable.
return { project_root = project_root, find_file = find_file }
