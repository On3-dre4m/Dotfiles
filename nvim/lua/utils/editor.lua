---@class utils.editor
local M = {}

--- Get the current working directory
---@return string
local function get_cwd()
	return vim.uv.cwd() or vim.fn.getcwd()
end

--- Normalize a path (resolve symlinks, ensure consistent format)
---@param path string
---@return string
local function normalize(path)
	path = vim.fs.normalize(path)
	return vim.uv.fs_realpath(path) or path
end

--- Get the root_dir of the first LSP client attached to the current buffer
---@return string|nil
local function get_lsp_root()
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
		local root = client.root_dir
		if root and root ~= "" then
			return root
		end
	end
	return nil
end

--- Find the project root directory
---@return string
local function get_root()
	return normalize(get_lsp_root() or get_cwd())
end

--- Copy selected lines as a Markdown codeblock with filename and line number
function M.copy_as_codeblock()
	local filepath = vim.api.nvim_buf_get_name(0)
	if filepath == "" then
		vim.notify("Buffer has no file name", vim.log.levels.WARN)
		return
	end

	-- Live selection while in visual mode, last-selection marks otherwise
	local mode = vim.fn.mode()
	local a, b
	if mode == "v" or mode == "V" or mode == "\22" then
		a, b = vim.fn.line("v"), vim.fn.line(".")
	else
		a, b = vim.fn.line("'<"), vim.fn.line("'>")
	end
	local start_line, end_line = math.min(a, b), math.max(a, b)
	local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)

	-- Path relative to root; ~-abbreviated when the file is outside it
	local root = get_root()
	local abs = normalize(filepath)
	local relative = vim.fs.relpath and vim.fs.relpath(root, abs)
	if not relative then
		if abs:sub(1, #root + 1) == root .. "/" then
			relative = abs:sub(#root + 2)
		else
			relative = vim.fn.fnamemodify(abs, ":~")
		end
	end

	-- Fence language: extension first, filetype as fallback
	local ext = vim.fn.fnamemodify(filepath, ":e")
	local lang = ext ~= "" and ext or vim.bo.filetype

	local text = string.format('```%s filename="%s" line=%d\n%s\n```', lang, relative, start_line, table.concat(lines, "\n"))
	vim.fn.setreg("+", text)
	vim.notify("Copied " .. #lines .. " lines as codeblock", vim.log.levels.INFO)
end
function M.yank_relative_path_with_line()
	local path = vim.fn.expand("%:.") .. "#L" .. vim.fn.line(".")
	vim.fn.setreg("+", path)
	vim.notify("Yanked: " .. path, vim.log.levels.INFO)
end

function M.yank_absolute_path_with_line()
	local path = vim.fn.expand("%:p") .. "#L" .. vim.fn.line(".")
	vim.fn.setreg("+", path)
	vim.notify("Yanked: " .. path, vim.log.levels.INFO)
end

return M
