-- Project root detection shared by LSP configs and pickers.
--
-- `vim.fs.root` is not "nearest directory wins": it visits every ancestor
-- looking for the first marker name, then repeats for the second name. That is
-- why a `.git` marker listed first pins every buffer to the repository root.
-- Here the search instead walks up from the buffer and returns the first
-- directory containing *any* marker, so a package nested in a monorepo wins
-- over the repository root.
local M = {}

-- Packaging/config files that make a directory a Python project boundary.
M.python_markers = {
	"pyproject.toml",
	"ruff.toml",
	".ruff.toml",
	"ty.toml",
	"pyrightconfig.json",
	"mypy.ini",
	"tox.ini",
	"Pipfile",
	"Pipfile.lock",
	"poetry.lock",
	"pdm.lock",
	"uv.lock",
	"setup.py",
	"setup.cfg",
	"requirements.txt",
	".python-version",
	".venv",
}

-- Python servers still need a VCS fallback: a file can live inside a repo but
-- have no project metadata of its own. `.nvimroot` pins a boundary by hand.
M.python_root_markers = vim.list_extend(vim.deepcopy(M.python_markers), { ".nvimroot", ".git" })

-- Markers for the file picker and other language-agnostic lookups.
M.markers = vim.list_extend(vim.deepcopy(M.python_root_markers), {
	"Cargo.toml",
	"go.mod",
	"package.json",
	"Makefile",
})

---@param source string|integer Path or buffer number.
---@return string?
local function to_path(source)
	if type(source) == "number" then
		-- Terminal, oil, help and other special buffers have no meaningful path.
		if vim.bo[source].buftype ~= "" then
			return vim.fs.normalize(vim.uv.cwd())
		end
		source = vim.api.nvim_buf_get_name(source)
		if source == "" then
			return vim.fs.normalize(vim.uv.cwd())
		end
	end
	if type(source) ~= "string" or source == "" then
		return nil
	end
	local scheme = source:match("^(%a[%w+.-]*)://")
	if scheme then
		if scheme ~= "file" then
			return vim.fs.normalize(vim.uv.cwd())
		end
		source = vim.uri_to_fname(source)
	end
	return vim.fs.normalize(vim.fs.abspath(source))
end

---@param dir string
---@param names string[]|string
---@return boolean
local function has_marker(dir, names)
	if type(names) == "string" then
		names = { names }
	end
	for _, name in ipairs(names) do
		if type(name) == "table" then
			-- Nested lists are accepted by vim.fs.root; keep supporting them.
			if has_marker(dir, name) then
				return true
			end
		elseif type(name) == "string" and vim.uv.fs_lstat(vim.fs.joinpath(dir, name)) then
			return true
		end
	end
	return false
end

---Return the nearest project root above a path or buffer.
---
---`markers` defaults to the shared list. A project-specific override can be
---set with `vim.g.project_root` (or `b:project_root` for one buffer).
---@param source string|integer Path or buffer number.
---@param markers? string[] Marker names to use instead of the shared list.
---@return string?
function M.root(source, markers)
	local override = type(source) == "number" and vim.b[source].project_root or nil
	if type(override) ~= "string" or override == "" then
		override = vim.g.project_root
	end
	if type(override) == "string" and override ~= "" and vim.fn.isdirectory(override) == 1 then
		return vim.fs.normalize(vim.fs.abspath(override))
	end

	local path = to_path(source)
	if not path then
		return nil
	end

	local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
	local names = markers or M.markers
	-- $HOME often contains global tool configs (a stray ~/.ruff.toml, for
	-- example). Do not treat it as a project: a markerless file outside a
	-- repository should get no root instead of making the LSP scan all of home.
	local home = vim.fs.normalize(vim.uv.os_homedir())
	while dir and dir ~= "" do
		if dir == home then
			return nil
		end
		if has_marker(dir, names) then
			return dir
		end
		local parent = vim.fs.dirname(dir)
		if parent == dir then
			return nil
		end
		dir = parent
	end
end

return M
