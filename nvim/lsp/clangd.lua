-- Adapted from neovim/nvim-lspconfig. See README.md and LICENSE.md.
local function switch_source_header(bufnr, client)
	local params = vim.lsp.util.make_text_document_params(bufnr)
	---@diagnostic disable-next-line: param-type-mismatch
	client:request("textDocument/switchSourceHeader", params, function(err, result)
		if err then
			return vim.notify(err.message, vim.log.levels.ERROR)
		end
		if not result or result == "" then
			return vim.notify("Corresponding file cannot be determined")
		end
		vim.cmd.edit({ args = { vim.uri.to_fname(result) } })
	end, bufnr)
end

local function symbol_info(bufnr, client)
	local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
	---@diagnostic disable-next-line: param-type-mismatch
	client:request("textDocument/symbolInfo", params, function(err, result)
		if err or not result or #result == 0 then
			return
		end
		local info = result[1]
		vim.lsp.util.open_floating_preview({ "name: " .. info.name, "container: " .. info.containerName }, "", {
			focusable = false,
			focus = false,
			title = "Symbol Info",
		})
	end, bufnr)
end

---@class ClangdInitializeResult: lsp.InitializeResult
---@field offsetEncoding? string

---@type vim.lsp.Config
return {
	cmd = { "clangd" },
	filetypes = { "c", "c.doxygen", "cpp", "cpp.doxygen", "objc", "objcpp", "cuda" },
	root_markers = {
		".clangd",
		".clang-tidy",
		".clang-format",
		"compile_commands.json",
		"compile_flags.txt",
		"configure.ac",
		".git",
	},
	get_language_id = function(_, filetype)
		local ids = { objc = "objective-c", objcpp = "objective-cpp", cuda = "cuda-cpp" }
		return ids[filetype] or filetype
	end,
	capabilities = {
		textDocument = { completion = { editsNearCursor = true } },
		offsetEncoding = { "utf-8", "utf-16" },
	},
	---@param result ClangdInitializeResult
	on_init = function(client, result)
		if result.offsetEncoding then
			client.offset_encoding = result.offsetEncoding
		end
	end,
	on_attach = function(client, bufnr)
		vim.api.nvim_buf_create_user_command(bufnr, "LspClangdSwitchSourceHeader", function()
			switch_source_header(bufnr, client)
		end, { desc = "Switch between source/header" })
		vim.api.nvim_buf_create_user_command(bufnr, "LspClangdShowSymbolInfo", function()
			symbol_info(bufnr, client)
		end, { desc = "Show symbol info" })
	end,
}
