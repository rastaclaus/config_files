-- codecompanion.nvim: inline edits, chat and OpenAI-compatible model switcher.
--
-- The repository stays read-only: nvim/codecompanion.default.json is the
-- tracked template, while user overrides, API tokens and the active profile
-- live in ~/.local/share/nvim/codecompanion/profiles.json (mode 0600,
-- overridable via CODECOMPANION_PROFILES_FILE for isolated tests).
local M = {}

local uv = vim.uv
local api = vim.api

local TEMPLATE_PATH = vim.fs.joinpath(vim.fn.stdpath("config"), "codecompanion.default.json")
local CACHE_TTL_SECONDS = 300

-- Each profile may declare "adapter": "openai-compatible" (default) or
-- "deepseek". The adapter kind decides which CodeCompanion base adapter is
-- extended and which default chat/models paths are used, while base_url,
-- token, model and the rest of the profile fields stay profile-specific.
local ADAPTER_SPECS = {
	["openai-compatible"] = {
		module = "openai_compatible",
		chat_url = "/v1/chat/completions",
		models_endpoint = "/v1/models",
		default_base_url = "http://127.0.0.1:8080",
		default_token = "",
		default_model = "default",
	},
	deepseek = {
		module = "deepseek",
		chat_url = "/chat/completions",
		models_endpoint = "/models",
		default_base_url = "https://api.deepseek.com",
		default_token = "DEEPSEEK_API_KEY",
		default_model = "deepseek-v4-flash",
	},
}

local ADAPTER_ALIASES = {
	["openai-compatible"] = "openai-compatible",
	openai_compatible = "openai-compatible",
	openai = "openai-compatible",
	compatible = "openai-compatible",
	deepseek = "deepseek",
}

local _warned_adapters = {} ---@type table<string, boolean>

local _state = nil
local _model_cache = {} ---@type table<string, { expires: number, models: string[] }>
local _registered_keys = {} ---@type table<string, boolean>

---@return string
function M.user_config_path()
	if vim.env.CODECOMPANION_PROFILES_FILE and vim.env.CODECOMPANION_PROFILES_FILE ~= "" then
		return vim.fs.normalize(vim.env.CODECOMPANION_PROFILES_FILE)
	end
	return vim.fs.joinpath(vim.fn.stdpath("data"), "codecompanion", "profiles.json")
end

---@return string
function M.template_path()
	return TEMPLATE_PATH
end

---Resolve the adapter kind declared by a profile. Unknown or missing values
---fall back to "openai-compatible" so existing profiles keep working.
---@param prof? table
---@return string
function M.resolve_adapter_kind(prof)
	local raw = type(prof) == "table" and prof.adapter or nil
	if type(raw) ~= "string" or vim.trim(raw) == "" then
		return "openai-compatible"
	end
	local key = vim.trim(raw):lower()
	local kind = ADAPTER_ALIASES[key]
	if kind then
		return kind
	end
	if not _warned_adapters[key] then
		_warned_adapters[key] = true
		vim.notify(
			string.format("codecompanion: unknown adapter '%s', using openai-compatible", raw),
			vim.log.levels.WARN
		)
	end
	return "openai-compatible"
end

---Defaults (base URL, token, model, endpoints) for an adapter kind.
---@param kind? string
---@return table
function M.adapter_defaults(kind)
	return ADAPTER_SPECS[kind or "openai-compatible"] or ADAPTER_SPECS["openai-compatible"]
end

---Normalize an OpenAI-compatible base URL: trim trailing slashes and a trailing
---`/v1` (unless a custom chat_url/models_endpoint is set explicitly), so both
---`http://127.0.0.1:8080` and `http://127.0.0.1:8080/v1` work identically.
---@param raw string|nil
---@param keep_v1? boolean
---@return string
function M.normalize_base_url(raw, keep_v1)
	local url = vim.trim(tostring(raw or ""))
	url = url:gsub("/+$", "")
	if not keep_v1 then
		url = url:gsub("/v1$", "")
	end
	if url == "" then
		return "http://127.0.0.1:8080"
	end
	return url
end

---@param path string
---@return string|nil
local function read_text(path)
	local fd = io.open(path, "r")
	if not fd then
		return nil
	end
	local content = fd:read("*a")
	fd:close()
	return content
end

---@param path string
---@param content string
---@return boolean, string|nil
local function write_private_file(path, content)
	local dir = vim.fs.dirname(path)
	if vim.fn.isdirectory(dir) == 0 then
		vim.fn.mkdir(dir, "p", "0700")
	end
	local fd, open_err = uv.fs_open(path, "w", tonumber("600", 8))
	if not fd then
		return false, tostring(open_err)
	end
	local _, write_err = uv.fs_write(fd, content, 0)
	uv.fs_close(fd)
	pcall(uv.fs_chmod, path, tonumber("600", 8))
	if write_err then
		return false, tostring(write_err)
	end
	return true
end

---Ensure the user profiles JSON exists in ~/.local/share, seeding it from the
---repository template when absent.
---@param path? string
---@return string|nil, string|nil
function M.ensure_user_config(path)
	path = path or M.user_config_path()
	if uv.fs_stat(path) then
		return path, nil
	end
	local tpl = read_text(TEMPLATE_PATH) or '{\n  "active": {},\n  "profiles": {}\n}\n'
	local ok, err = write_private_file(path, tpl)
	if not ok then
		return nil, err
	end
	return path, nil
end

---Pretty-print a Lua value as deterministic 2-space indented JSON.
---@param val any
---@param indent? number
---@return string
local function encode_pretty_json(val, indent)
	indent = indent or 0
	local t = type(val)
	if t == "nil" then
		return "null"
	elseif t == "boolean" or t == "number" then
		return tostring(val)
	elseif t == "string" then
		return vim.json.encode(val)
	elseif t ~= "table" then
		return vim.json.encode(tostring(val))
	end

	local pad = string.rep("  ", indent)
	local inner = string.rep("  ", indent + 1)

	if vim.islist(val) then
		if #val == 0 then
			return "[]"
		end
		local items = {}
		for _, item in ipairs(val) do
			items[#items + 1] = inner .. encode_pretty_json(item, indent + 1)
		end
		return "[\n" .. table.concat(items, ",\n") .. "\n" .. pad .. "]"
	end

	local keys = vim.tbl_keys(val)
	if #keys == 0 then
		return "{}"
	end
	local priority = {
		active = 1,
		profiles = 2,
		profile = 3,
		label = 4,
		adapter = 5,
		base_url = 6,
		token = 7,
		model = 8,
		models = 9,
		temperature = 10,
		reasoning_effort = 11,
		chat_url = 12,
		models_endpoint = 13,
		extra_body = 14,
		merge_system_messages = 15,
	}
	table.sort(keys, function(a, b)
		local pa, pb = priority[a] or 100, priority[b] or 100
		if pa ~= pb then
			return pa < pb
		end
		return tostring(a) < tostring(b)
	end)

	local parts = {}
	for _, k in ipairs(keys) do
		parts[#parts + 1] = inner .. vim.json.encode(tostring(k)) .. ": " .. encode_pretty_json(val[k], indent + 1)
	end
	return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
end

---@param path string
---@return table|nil, string|nil
local function decode_json_file(path)
	local raw = read_text(path)
	if not raw then
		return nil, "file not found: " .. path
	end
	local ok, data = pcall(vim.json.decode, raw, { luanil = { object = true, array = true } })
	if not ok or type(data) ~= "table" then
		return nil, "invalid JSON in " .. path .. ": " .. tostring(data)
	end
	return data, nil
end

---Load profiles: read ~/.local/share/nvim/codecompanion/profiles.json when it
---exists, otherwise fall back to the tracked template without writing anything
---to disk on startup.
---@param opts? { strict?: boolean }
---@return table
function M.load_state(opts)
	opts = opts or {}
	local user_path = M.user_config_path()
	local data, err

	if uv.fs_stat(user_path) then
		data, err = decode_json_file(user_path)
		if not data then
			vim.notify("codecompanion: " .. tostring(err), vim.log.levels.ERROR)
			if opts.strict then
				return _state or { active = {}, profiles = {} }
			end
		end
	end

	if not data then
		data, err = decode_json_file(TEMPLATE_PATH)
		if not data then
			vim.notify("codecompanion template: " .. tostring(err), vim.log.levels.WARN)
			data = { active = {}, profiles = {} }
		end
	end

	data.profiles = type(data.profiles) == "table" and data.profiles or {}
	data.active = type(data.active) == "table" and data.active or {}

	if not data.active.profile or not data.profiles[data.active.profile] then
		local names = vim.tbl_keys(data.profiles)
		table.sort(names)
		data.active.profile = data.profiles.strata and "strata" or names[1]
	end

	local active_prof = data.active.profile and data.profiles[data.active.profile] or nil
	if active_prof and (not data.active.model or data.active.model == "") then
		data.active.model = active_prof.model
	end

	_state = data
	return _state
end

---@return table
function M.get_state()
	return _state or M.load_state()
end

---Persist current state to ~/.local/share/nvim/codecompanion/profiles.json.
---@param state? table
---@return boolean, string|nil
function M.save_state(state)
	state = state or M.get_state()
	local path = M.user_config_path()
	local payload = encode_pretty_json(state) .. "\n"
	local ok, err = write_private_file(path, payload)
	if not ok then
		vim.notify("codecompanion: failed to write " .. path .. ": " .. tostring(err), vim.log.levels.ERROR)
		return false, err
	end
	_state = state
	return true, nil
end

---Resolve a token specification into the actual secret string (or nil if none):
---  "" / nil        -> nil (no Authorization header sent)
---  "cmd:..."       -> stdout of command (e.g. "cmd:secret-tool lookup service openai")
---  "file:..."      -> trimmed file contents
---  "ENV_VAR_NAME"  -> os.getenv("ENV_VAR_NAME") when matching ^[A-Z_][A-Z0-9_]*$;
---                     if that env var is unset, returns nil instead of sending
---                     the literal variable name as a Bearer token.
---  anything else   -> literal token string
---@param spec string|nil
---@return string|nil
function M.resolve_token(spec)
	if type(spec) ~= "string" then
		return nil
	end
	spec = vim.trim(spec)
	if spec == "" then
		return nil
	end
	if spec:match("^cmd:") then
		local cmd = vim.trim(spec:sub(5))
		local res = vim.system({ "sh", "-c", cmd }, { text = true }):wait(5000)
		if res.code ~= 0 then
			vim.notify("codecompanion token cmd failed: " .. vim.trim(res.stderr or cmd), vim.log.levels.WARN)
			return nil
		end
		local out = vim.trim(res.stdout or "")
		return out ~= "" and out or nil
	end
	if spec:match("^file:") then
		local fpath = vim.fs.normalize(vim.trim(spec:sub(6)))
		local content = read_text(fpath)
		if not content then
			vim.notify("codecompanion token file missing: " .. fpath, vim.log.levels.WARN)
			return nil
		end
		local out = vim.trim(content)
		return out ~= "" and out or nil
	end
	if spec:match("^[A-Z_][A-Z0-9_]*$") then
		local val = os.getenv(spec)
		if val and vim.trim(val) ~= "" then
			return vim.trim(val)
		end
		return nil
	end
	return spec
end

---@param profile_name string
---@param prof table
---@param opts? { force?: boolean, quiet?: boolean }
---@return string[]
function M.fetch_models(profile_name, prof, opts)
	opts = opts or {}
	local spec = ADAPTER_SPECS[M.resolve_adapter_kind(prof)]
	local base_url = M.normalize_base_url(prof.base_url, prof.chat_url ~= nil or prof.models_endpoint ~= nil)
	local endpoint = prof.models_endpoint or spec.models_endpoint
	local cache_key = profile_name .. "|" .. base_url .. endpoint

	if not opts.force then
		local cached = _model_cache[cache_key]
		if cached and cached.expires > os.time() and #cached.models > 0 then
			return cached.models
		end
	end

	local fallback = {}
	local seen = {}
	local function add(m)
		if type(m) == "string" and m ~= "" and not seen[m] then
			seen[m] = true
			fallback[#fallback + 1] = m
		end
	end
	add(prof.model)
	if type(prof.models) == "table" then
		for _, m in ipairs(prof.models) do
			add(m)
		end
	end

	if vim.fn.executable("curl") ~= 1 then
		return fallback
	end

	local args = { "curl", "-fsSL", "--max-time", "3", "-H", "Accept: application/json" }
	local token = M.resolve_token(prof.token)
	if token then
		vim.list_extend(args, { "-H", "Authorization: Bearer " .. token })
	end
	args[#args + 1] = base_url .. endpoint

	local res = vim.system(args, { text = true }):wait(3500)
	if res.code ~= 0 or not res.stdout or res.stdout == "" then
		if not opts.quiet then
			vim.notify(
				string.format("codecompanion: %s unavailable, using configured model list", base_url .. endpoint),
				vim.log.levels.INFO
			)
		end
		return fallback
	end

	local ok, decoded = pcall(vim.json.decode, res.stdout, { luanil = { object = true } })
	if not ok or type(decoded) ~= "table" or type(decoded.data) ~= "table" then
		return fallback
	end

	local live = {}
	local live_seen = {}
	for _, entry in ipairs(decoded.data) do
		local id = type(entry) == "table" and (entry.id or entry.name) or nil
		if type(id) == "string" and id ~= "" and not live_seen[id] then
			live_seen[id] = true
			live[#live + 1] = id
		end
	end

	if #live == 0 then
		return fallback
	end

	for _, m in ipairs(fallback) do
		if not live_seen[m] then
			live[#live + 1] = m
		end
	end

	_model_cache[cache_key] = {
		expires = os.time() + CACHE_TTL_SECONDS,
		models = live,
	}
	return live
end

---Fold every `system` message into a single message placed first. Some
---OpenAI-compatible servers (vLLM/llama.cpp with Qwen-style chat templates)
---reject requests where a system message is not the very first one, while
---CodeCompanion can append prompt-library and tool system prompts after the
---main one. Non-text system content is left untouched.
---@param messages table
---@return table
function M.merge_system_messages(messages)
	if type(messages) ~= "table" then
		return messages
	end

	local systems, rest = {}, {}
	for _, msg in ipairs(messages) do
		if type(msg) == "table" and msg.role == "system" then
			if type(msg.content) ~= "string" then
				return messages
			end
			systems[#systems + 1] = msg.content
		else
			rest[#rest + 1] = msg
		end
	end

	if #systems == 0 or (#systems == 1 and type(messages[1]) == "table" and messages[1].role == "system") then
		return messages
	end

	local merged = { { role = "system", content = table.concat(systems, "\n\n") } }
	vim.list_extend(merged, rest)
	return merged
end

---Build a CodeCompanion HTTP adapter factory for one profile.
---@param name string
---@param prof table
---@return fun(): table
local function make_adapter_factory(name, prof)
	return function()
		local state = M.get_state()
		local current_prof = (state.profiles and state.profiles[name]) or prof
		local kind = M.resolve_adapter_kind(current_prof)
		local spec = ADAPTER_SPECS[kind]
		local has_custom_paths = current_prof.chat_url ~= nil or current_prof.models_endpoint ~= nil
		local base_url = M.normalize_base_url(current_prof.base_url, has_custom_paths)
		local chat_url = current_prof.chat_url or spec.chat_url
		local models_endpoint = current_prof.models_endpoint or spec.models_endpoint

		local default_model = current_prof.model
		if state.active and state.active.profile == name and state.active.model and state.active.model ~= "" then
			default_model = state.active.model
		end
		if not default_model or default_model == "" then
			default_model = spec.default_model
		end

		local ok_base, base_module = pcall(require, "codecompanion.adapters.http." .. spec.module)
		if not ok_base then
			base_module = require("codecompanion.adapters.http.openai_compatible")
		end
		local base_adapter = vim.deepcopy(base_module)
		-- Only the generic OpenAI-compatible adapter exposes handlers.form_messages;
		-- DeepSeek folds system messages inside its own request.build_messages.
		local base_form_messages
		if kind == "openai-compatible" and base_adapter.handlers then
			base_form_messages = base_adapter.handlers.form_messages
		end

		base_adapter.headers = {
			["Content-Type"] = "application/json",
		}
		base_adapter.env = {}
		if kind == "deepseek" then
			-- DeepSeek has a literal URL and native paths (/chat/completions,
			-- /models) instead of the ${url}${chat_url} template.
			base_adapter.url = base_url .. chat_url
		else
			base_adapter.env.url = base_url
			base_adapter.env.chat_url = chat_url
			base_adapter.env.models_endpoint = models_endpoint
		end
		if type(current_prof.token) == "string" and vim.trim(current_prof.token) ~= "" then
			base_adapter.env.api_key = function()
				return M.resolve_token(current_prof.token) or ""
			end
			base_adapter.headers.Authorization = function(adapter)
				local key = adapter.env_replaced and adapter.env_replaced.api_key or ""
				if key ~= "" then
					return "Bearer " .. key
				end
				return nil
			end
		end

		local schema = {
			model = {
				order = 1,
				mapping = "parameters",
				type = "enum",
				desc = kind == "deepseek" and "DeepSeek model ID" or "ID of the OpenAI-compatible model",
				default = default_model,
				choices = function()
					local choices = M.fetch_models(name, current_prof, { quiet = true })
					if #choices == 0 then
						return { default_model }
					end
					return choices
				end,
			},
		}

		if current_prof.temperature ~= nil then
			schema.temperature = {
				order = 2,
				mapping = "parameters",
				type = "number",
				optional = true,
				default = current_prof.temperature,
				desc = "Sampling temperature",
			}
		end

		local reasoning_effort = current_prof.reasoning_effort
		if reasoning_effort ~= nil and reasoning_effort ~= "" then
			local choices = { "off", "low", "medium", "high" }
			if kind == "deepseek" then
				-- DeepSeek V4 accepts only high/max; an unsupported value is ignored
				-- so the adapter default (max) applies instead of failing validation.
				choices = { "high", "max" }
				if not vim.tbl_contains(choices, reasoning_effort) then
					reasoning_effort = nil
				end
			end
			if reasoning_effort then
				schema.reasoning_effort = {
					order = 3,
					mapping = "parameters",
					type = "enum",
					optional = true,
					default = reasoning_effort,
					choices = choices,
					desc = "Reasoning effort for hybrid/thinking models",
				}
			end
		end

		local extra_body = type(current_prof.extra_body) == "table" and vim.deepcopy(current_prof.extra_body) or {}

		-- CodeCompanion can emit more than one system message per request (the
		-- main prompt plus prompt-library and tool prompts). vLLM/llama.cpp
		-- servers using Qwen-style chat templates reject anything but a single
		-- system message at position 0 with "System message must be at the
		-- beginning", so fold them into one. Set "merge_system_messages": false
		-- on a profile to keep the original message layout.
		local handlers
		if current_prof.merge_system_messages ~= false and base_form_messages then
			handlers = {
				form_messages = function(self, messages)
					return base_form_messages(self, M.merge_system_messages(messages))
				end,
			}
		end

		return require("codecompanion.adapters").extend(base_adapter, {
			name = name,
			formatted_name = current_prof.label or name,
			body = extra_body,
			handlers = handlers,
			opts = {
				stream = current_prof.stream ~= false,
				tools = current_prof.tools ~= false,
				vision = current_prof.vision == true,
			},
			schema = schema,
		})
	end
end

---@return table<string, any>
local function build_http_adapters(state)
	local http = {
		opts = {
			show_presets = false,
			show_model_choices = true,
			allow_insecure = false,
		},
	}
	for name, prof in pairs(state.profiles or {}) do
		http[name] = make_adapter_factory(name, prof)
	end
	return http
end

---@return table
local function active_adapter_spec(state)
	local prof_name = state.active and state.active.profile or "strata"
	local prof = state.profiles and state.profiles[prof_name] or {}
	local model = (state.active and state.active.model) or prof.model
	if model and model ~= "" then
		return { name = prof_name, model = model }
	end
	return prof_name
end

---Sync CodeCompanion's live runtime config (adapters + default interactions +
---any open chat buffer) after profiles or active selection changed.
function M.apply_runtime()
	local ok_cfg, config = pcall(require, "codecompanion.config")
	if not ok_cfg or not config or not config.adapters then
		return
	end

	local state = M.get_state()

	for key, _ in pairs(_registered_keys) do
		if not state.profiles[key] then
			config.adapters.http[key] = nil
			_registered_keys[key] = nil
		end
	end
	for name, prof in pairs(state.profiles) do
		config.adapters.http[name] = make_adapter_factory(name, prof)
		_registered_keys[name] = true
	end

	local spec = active_adapter_spec(state)
	local prof_name = type(spec) == "table" and spec.name or spec
	config.interactions.chat.adapter = spec
	config.interactions.inline.adapter = spec
	config.interactions.cmd.adapter = prof_name
	config.interactions.background.adapter = spec

	local ok_chat, chat_mod = pcall(require, "codecompanion.interactions.chat")
	if ok_chat and type(chat_mod.buf_get_chat) == "function" then
		local model = type(spec) == "table" and spec.model or nil
		local seen_chats = {}
		local function sync_chat(chat)
			if not chat or type(chat) ~= "table" or not chat.adapter or seen_chats[chat] then
				return
			end
			seen_chats[chat] = true
			if chat.adapter.name ~= prof_name then
				pcall(chat.change_adapter, chat, { adapter = prof_name, model = model })
			elseif model and chat.settings and chat.settings.model ~= model then
				pcall(chat.change_model, chat, { model = model })
			end
		end
		if type(chat_mod.last_chat) == "function" then
			sync_chat(chat_mod.last_chat())
		end
		for _, bufnr in ipairs(api.nvim_list_bufs()) do
			if api.nvim_buf_is_valid(bufnr) then
				local ok_b, c = pcall(chat_mod.buf_get_chat, bufnr)
				if ok_b then
					sync_chat(c)
				end
			end
		end
	end
end

---Switch active profile and/or model, update runtime and persist to user JSON.
---@param profile_name string
---@param model? string
---@param opts? { persist?: boolean, silent?: boolean }
---@return boolean
function M.use(profile_name, model, opts)
	opts = opts or {}
	local state = M.get_state()
	local prof = state.profiles[profile_name]
	if not prof then
		vim.notify("codecompanion: unknown profile '" .. tostring(profile_name) .. "'", vim.log.levels.ERROR)
		return false
	end

	local chosen_model = (model and model ~= "") and model or prof.model or ""
	state.active = {
		profile = profile_name,
		model = chosen_model,
	}
	if chosen_model ~= "" then
		prof.model = chosen_model
	end

	M.apply_runtime()

	if opts.persist ~= false then
		M.ensure_user_config()
		M.save_state(state)
	end

	if not opts.silent then
		local label = prof.label or profile_name
		vim.notify(
			string.format(
				"AI model: %s · %s (%s)",
				label,
				chosen_model ~= "" and chosen_model or "default",
				prof.base_url
			),
			vim.log.levels.INFO
		)
	end
	return true
end

---Interactive model/profile picker via vim.ui.select (backed by fzf-lua).
---@param opts? { refresh?: boolean }
function M.select_model(opts)
	opts = opts or {}
	local state = M.get_state()
	local names = vim.tbl_keys(state.profiles)
	if #names == 0 then
		vim.notify("codecompanion: no profiles configured", vim.log.levels.WARN)
		return
	end

	local active_prof = state.active and state.active.profile or nil
	table.sort(names, function(a, b)
		if a == active_prof then
			return true
		elseif b == active_prof then
			return false
		end
		return a < b
	end)

	vim.ui.select(names, {
		prompt = "AI Profile> ",
		format_item = function(name)
			local p = state.profiles[name]
			local mark = name == active_prof and "* " or "  "
			local cur_model = (name == active_prof and state.active.model) or p.model or "?"
			return string.format(
				"%s%-14s  %-18s  %-24s  %s",
				mark,
				p.label or name,
				M.resolve_adapter_kind(p),
				cur_model,
				p.base_url or ""
			)
		end,
	}, function(chosen_profile)
		if not chosen_profile then
			return
		end
		local prof = state.profiles[chosen_profile]
		local models = M.fetch_models(chosen_profile, prof, { force = opts.refresh })
		local current_model = (chosen_profile == active_prof and state.active.model) or prof.model

		local items = {}
		if current_model and current_model ~= "" then
			items[#items + 1] = current_model
		end
		for _, m in ipairs(models) do
			if m ~= current_model then
				items[#items + 1] = m
			end
		end
		local manual_entry = "[Enter model name manually...]"
		local refresh_entry = "[Refresh /v1/models from endpoint...]"
		items[#items + 1] = manual_entry
		items[#items + 1] = refresh_entry

		vim.ui.select(items, {
			prompt = string.format("Model (%s)> ", prof.label or chosen_profile),
			format_item = function(item)
				if item == manual_entry or item == refresh_entry then
					return "  " .. item
				end
				return (item == current_model and "* " or "  ") .. item
			end,
		}, function(chosen_model)
			if not chosen_model then
				return
			end
			if chosen_model == refresh_entry then
				_model_cache = {}
				vim.schedule(function()
					M.select_model({ refresh = true })
				end)
				return
			end
			if chosen_model == manual_entry then
				vim.ui.input({
					prompt = "Model ID: ",
					default = current_model or "",
				}, function(input_model)
					if input_model and vim.trim(input_model) ~= "" then
						local m = vim.trim(input_model)
						prof.models = type(prof.models) == "table" and prof.models or {}
						if not vim.tbl_contains(prof.models, m) then
							table.insert(prof.models, 1, m)
						end
						M.use(chosen_profile, m)
					end
				end)
				return
			end
			M.use(chosen_profile, chosen_model)
		end)
	end)
end

---Open ~/.local/share/nvim/codecompanion/profiles.json in a buffer, seeding it
---from nvim/codecompanion.default.json if it does not exist yet.
function M.edit_profiles_file()
	local path, err = M.ensure_user_config()
	if not path then
		vim.notify("codecompanion: cannot create profiles file: " .. tostring(err), vim.log.levels.ERROR)
		return
	end
	vim.cmd.edit(vim.fn.fnameescape(path))
end

---Interactive wizard to create or update an endpoint (profile, adapter,
---base_url, token, model) and activate it immediately.
function M.configure_endpoint()
	local state = M.get_state()
	local actions = {
		"Configure / add endpoint via prompts (adapter, base_url, token, model)",
		"Open profiles.json in editor (" .. M.user_config_path() .. ")",
	}

	vim.ui.select(actions, { prompt = "AI Endpoint Config> " }, function(choice)
		if not choice then
			return
		end
		if choice:find("^Open profiles%.json") then
			M.edit_profiles_file()
			return
		end

		local cur_name = (state.active and state.active.profile) or "strata"
		vim.ui.input({ prompt = "Profile key (e.g. strata, vllm, work_gw): ", default = cur_name }, function(name)
			name = name and vim.trim(name) or ""
			if name == "" then
				return
			end
			if not name:match("^[%w_%-]+$") then
				vim.notify("Profile key must contain only letters, digits, '_' or '-'", vim.log.levels.ERROR)
				return
			end
			local existing = state.profiles[name] or {}
			local current_kind = M.resolve_adapter_kind(existing)
			vim.ui.select({ "openai-compatible", "deepseek" }, {
				prompt = "Adapter type> ",
				format_item = function(item)
					return (item == current_kind and "* " or "  ") .. item
				end,
			}, function(adapter_choice)
				if not adapter_choice then
					return
				end
				local kind = M.resolve_adapter_kind({ adapter = adapter_choice })
				local defaults = M.adapter_defaults(kind)
				vim.ui.input({
					prompt = "Base URL (with or without /v1): ",
					default = existing.base_url or defaults.default_base_url,
				}, function(base_url)
					if not base_url or vim.trim(base_url) == "" then
						return
					end
					vim.ui.input({
						prompt = "Token (empty, ENV_VAR, cmd:secret-tool ..., or literal): ",
						default = existing.token or defaults.default_token,
					}, function(token)
						if token == nil then
							return
						end
						local clean_url = M.normalize_base_url(base_url, adapter_choice ~= "openai-compatible")
						local temp_prof = vim.tbl_extend("force", existing, {
							adapter = adapter_choice,
							base_url = clean_url,
							token = vim.trim(token),
						})
						local discovered = M.fetch_models(name, temp_prof, { force = true, quiet = true })
						local default_model = existing.model or discovered[1] or defaults.default_model

						vim.ui.input({
							prompt = "Default model: ",
							default = default_model,
						}, function(model)
							if not model or vim.trim(model) == "" then
								return
							end
							model = vim.trim(model)
							local models = type(existing.models) == "table" and vim.deepcopy(existing.models) or {}
							if not vim.tbl_contains(models, model) then
								table.insert(models, 1, model)
							end
							for _, dm in ipairs(discovered) do
								if not vim.tbl_contains(models, dm) then
									models[#models + 1] = dm
								end
							end

							M.ensure_user_config()
							state.profiles[name] = vim.tbl_extend("force", existing, {
								label = existing.label or name,
								adapter = adapter_choice,
								base_url = clean_url,
								token = vim.trim(token),
								model = model,
								models = models,
							})
							_model_cache = {}
							M.use(name, model)
						end)
					end)
				end)
			end)
		end)
	end)
end

---@return string
function M.status()
	local state = M.get_state()
	local name = state.active and state.active.profile or "?"
	local prof = state.profiles and state.profiles[name] or {}
	local model = (state.active and state.active.model) or prof.model or "?"
	return string.format(
		"%s · %s · %s (%s)",
		prof.label or name,
		M.resolve_adapter_kind(prof),
		model,
		prof.base_url or "?"
	)
end

---@return table
local function build_prompt_library()
	local function selected_code(context)
		return require("codecompanion.helpers.code").get_code(context.start_line, context.end_line)
	end

	return {
		["Pytest для выделения"] = {
			interaction = "chat",
			description = "Сгенерировать pytest-тесты с parametrize и граничными случаями",
			opts = {
				alias = "pytest",
				modes = { "v" },
				auto_submit = true,
				stop_context_insertion = true,
			},
			prompts = {
				{
					role = "system",
					content = "Ты опытный Python-разработчик. Пиши лаконичные и самодостаточные unit-тесты на pytest с использованием @pytest.mark.parametrize и unittest.mock при необходимости. Покрывай happy path, граничные значения и ожидаемые исключения. Выводи только валидный Python-код без лишних вступлений.",
				},
				{
					role = "user",
					content = function(context)
						local code = selected_code(context)
						return string.format(
							"Файл: `%s`\nСгенерируй pytest-тесты для следующего кода:\n\n```%s\n%s\n```",
							context.filename or context.path or "module.py",
							context.filetype or "python",
							code
						)
					end,
				},
			},
		},

		["Строгая типизация и Ruff/ty"] = {
			interaction = "inline",
			description = "Добавить строгие аннотации типов Python 3.12+ без смены логики",
			opts = {
				alias = "types",
				modes = { "v" },
				auto_submit = true,
			},
			prompts = {
				{
					role = "system",
					content = "Ты эксперт по типизации Python 3.12+. Добавь строгие и точные аннотации типов (collections.abc, X | None, TypeAlias/TypedDict при необходимости), приведи сигнатуры к стандартам mypy --strict и ruff, не меняя бизнес-логику и поведение кода.",
				},
				{
					role = "user",
					content = function(context)
						return "Добавь строгую типизацию в выделенный фрагмент:\n\n```"
							.. (context.filetype or "python")
							.. "\n"
							.. selected_code(context)
							.. "\n```"
					end,
				},
			},
		},

		["Pydantic v2 схема из структуры"] = {
			interaction = "inline",
			description = "Преобразовать JSON / dict / SQL DDL в модели Pydantic v2",
			opts = {
				alias = "pydantic",
				modes = { "v" },
				auto_submit = true,
			},
			prompts = {
				{
					role = "system",
					content = "Преобразуй входной JSON, словарь Python или SQL-схему в идиоматичные вложенные модели Pydantic v2 (BaseModel, ConfigDict, Field, строгие типы Python 3.12+). Не добавляй лишних пояснений.",
				},
				{
					role = "user",
					content = function(context)
						return "Сгенерируй модели Pydantic v2 по этому фрагменту:\n\n"
							.. selected_code(context)
					end,
				},
			},
		},
		["msgspec.Struct схема из структуры"] = {
			interaction = "inline",
			description = "Преобразовать JSON / dict / SQL DDL в модели msgspec.Struct",
			opts = {
				alias = "msgspec",
				modes = { "v" },
				auto_submit = true,
			},
			prompts = {
				{
					role = "system",
					content = "Преобразуй входной JSON, словарь Python или SQL-схему в идиоматичные вложенные модели msgspec  (Struct, annotations, Field, строгие типы Python 3.12+). Не добавляй лишних пояснений.",
				},
				{
					role = "user",
					content = function(context)
						return "Сгенерируй модели msgspec.Struct по этому фрагменту:\n\n"
							.. selected_code(context)
					end,
				},
			},
		},

		["Перевод I/O кода на asyncio"] = {
			interaction = "inline",
			description = "Переписать синхронный I/O-код на async/await (httpx, asyncpg)",
			opts = {
				alias = "async",
				modes = { "v" },
				auto_submit = true,
			},
			prompts = {
				{
					role = "system",
					content = "Переведи синхронный код на идиоматичный asyncio (requests -> httpx.AsyncClient, psycopg/sqlite -> asyncpg/aiosqlite, time.sleep -> asyncio.sleep), аккуратно расставив async/await и async with без потери обработки ошибок.",
				},
				{
					role = "user",
					content = function(context)
						return "Перепиши этот фрагмент на asyncio:\n\n```"
							.. (context.filetype or "python")
							.. "\n"
							.. selected_code(context)
							.. "\n```"
					end,
				},
			},
		},

		["Исправить ошибки LSP / линтера"] = {
			interaction = "inline",
			description = "Точечно исправить код по диагностике LSP в текущей строке или выделении",
			opts = {
				alias = "fix",
				modes = { "n", "v" },
				auto_submit = true,
			},
			prompts = {
				{
					role = "system",
					content = "Исправь ошибки компилятора, тайпчекера или линтера минимальной точечной правкой, сохранив исходную архитектуру, имена и стиль кода.",
				},
				{
					role = "user",
					content = function(context)
						local code_helper = require("codecompanion.helpers.code")
						local s = context.start_line or context.cursor_pos[1]
						local e = context.end_line or s
						if e == s then
							s = math.max(1, s - 5)
							e = math.min(context.line_count or e, e + 5)
						end
						local diags = code_helper.get_diagnostics(s, e, context.bufnr)
						local diag_lines = {}
						for _, d in ipairs(diags) do
							diag_lines[#diag_lines + 1] =
								string.format("- line %d [%s]: %s", d.line_number, d.severity, d.message)
						end
						local diag_text = #diag_lines > 0 and table.concat(diag_lines, "\n")
							or "(явных диагностик на диапазоне нет, проверь очевидные ошибки в коде)"
						return string.format(
							"Диагностика LSP:\n%s\n\nКод:\n```%s\n%s\n```",
							diag_text,
							context.filetype or "",
							code_helper.get_code(s, e, { show_line_numbers = true })
						)
					end,
				},
			},
		},
	}
end

local function setup_commands_and_keymaps()
	api.nvim_create_user_command("CodeCompanionModel", function(opts)
		local arg = vim.trim(opts.args or "")
		if arg == "" then
			M.select_model()
			return
		end
		if arg == "status" then
			vim.notify("AI model: " .. M.status(), vim.log.levels.INFO)
			return
		end
		if arg == "refresh" then
			_model_cache = {}
			M.select_model({ refresh = true })
			return
		end
		local prof_name, model = arg:match("^(%S+)%s+(.+)$")
		prof_name = prof_name or arg
		M.use(prof_name, model)
	end, {
		nargs = "*",
		desc = "Switch OpenAI-compatible profile and model",
		complete = function(arg_lead, cmdline)
			local state = M.get_state()
			local parts = vim.split(vim.trim(cmdline), "%s+")
			if #parts <= 1 or (#parts == 2 and cmdline:sub(-1) ~= " ") then
				local items = vim.tbl_keys(state.profiles)
				table.sort(items)
				vim.list_extend(items, { "status", "refresh" })
				return vim.tbl_filter(function(item)
					return item:find(vim.pesc(arg_lead), 1, true) == 1
				end, items)
			end
			local prof_name = parts[2]
			local prof = state.profiles[prof_name]
			if not prof then
				return {}
			end
			local models = M.fetch_models(prof_name, prof, { quiet = true })
			return vim.tbl_filter(function(item)
				return item:find(vim.pesc(arg_lead), 1, true) == 1
			end, models)
		end,
	})

	api.nvim_create_user_command("CodeCompanionEndpoint", function(opts)
		if vim.trim(opts.args or "") == "edit" then
			M.edit_profiles_file()
		else
			M.configure_endpoint()
		end
	end, {
		nargs = "?",
		desc = "Configure OpenAI-compatible base_url, token and model",
		complete = function()
			return { "edit" }
		end,
	})

	local group = api.nvim_create_augroup("CodeCompanionLocalProfiles", { clear = true })
	api.nvim_create_autocmd("BufWritePost", {
		group = group,
		callback = function(args)
			local written = vim.fs.normalize(api.nvim_buf_get_name(args.buf))
			if written == M.user_config_path() then
				_model_cache = {}
				M.load_state({ strict = true })
				M.apply_runtime()
				vim.notify("codecompanion profiles reloaded: " .. M.status(), vim.log.levels.INFO)
			end
		end,
	})

	vim.keymap.set("n", "<leader>aa", "<Cmd>CodeCompanionChat Toggle<CR>", { desc = "Toggle AI chat" })
	vim.keymap.set("v", "<leader>aa", "<Cmd>CodeCompanionChat Add<CR>", { desc = "Add selection to AI chat" })
	vim.keymap.set({ "n", "v" }, "<leader>ai", ":CodeCompanion ", { desc = "AI inline edit / prompt" })
	vim.keymap.set({ "n", "v" }, "<leader>ac", "<Cmd>CodeCompanionActions<CR>", { desc = "AI action palette" })
	vim.keymap.set("n", "<leader>am", function()
		M.select_model()
	end, { desc = "Switch AI profile / model" })
	vim.keymap.set("n", "<leader>aE", function()
		M.configure_endpoint()
	end, { desc = "Configure AI endpoint (URL/token/model)" })
	vim.keymap.set("n", "<leader>ae", function()
		M.edit_profiles_file()
	end, { desc = "Edit AI profiles.json" })

	vim.keymap.set("v", "<leader>at", "<Cmd>CodeCompanion /pytest<CR>", { desc = "Generate pytest for selection" })
	vim.keymap.set("v", "<leader>ay", "<Cmd>CodeCompanion /types<CR>", { desc = "Add strict Python types" })
	vim.keymap.set("v", "<leader>ap", "<Cmd>CodeCompanion /pydantic<CR>", { desc = "Convert selection to Pydantic v2" })
	vim.keymap.set("v", "<leader>as", "<Cmd>CodeCompanion /async<CR>", { desc = "Convert selection to asyncio" })
	vim.keymap.set({ "n", "v" }, "<leader>af", "<Cmd>CodeCompanion /fix<CR>", { desc = "Fix LSP diagnostics with AI" })
end

function M.setup()
	local ok, codecompanion = pcall(require, "codecompanion")
	if not ok then
		vim.notify("codecompanion: " .. tostring(codecompanion), vim.log.levels.WARN)
		return
	end

	local state = M.load_state()
	local spec = active_adapter_spec(state)
	local cmd_adapter = type(spec) == "table" and spec.name or spec

	for name, _ in pairs(state.profiles) do
		_registered_keys[name] = true
	end

	codecompanion.setup({
		opts = {
			language = "Russian",
		},
		adapters = {
			http = build_http_adapters(state),
			acp = {
				opts = {
					show_presets = false,
				},
			},
		},
		interactions = {
			chat = {
				adapter = spec,
				roles = {
					llm = function(adapter)
						local model = adapter.model and adapter.model.name
							or (type(adapter.schema and adapter.schema.model and adapter.schema.model.default) == "string" and adapter.schema.model.default)
							or ""
						if model ~= "" then
							return string.format("%s · %s", adapter.formatted_name, model)
						end
						return adapter.formatted_name
					end,
					user = "Me",
				},
			},
			inline = {
				adapter = spec,
			},
			cmd = {
				adapter = cmd_adapter,
			},
			background = {
				adapter = spec,
			},
		},
		display = {
			action_palette = {
				provider = "fzf_lua",
			},
			chat = {
				window = {
					layout = "vertical",
					width = 0.45,
					border = "rounded",
				},
			},
		},
		prompt_library = build_prompt_library(),
	})

	setup_commands_and_keymaps()
end

return M
