local M = {}

-- Constants
local SOLID_LEFT_ARROW = "\u{e0ba}" -- nf-ple-lower_right_triangle
local SOLID_RIGHT_ARROW = "\u{e0b8}" -- nf-ple-lower_left_triangle
local MAX_NAME_LENGTH = 20
local TRUNCATE_TO = 17

---Read a highlight attribute, following links
---@param name string highlight group
---@param attr "fg"|"bg"
---@return number|nil
local function hl_attr(name, attr)
	local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
	if ok and hl and hl[attr] then
		return hl[attr]
	end
	return nil
end

---Return the first defined color from a list of {group, attr} candidates
---@param candidates table[]
---@param default number
---@return number
local function pick(candidates, default)
	for _, c in ipairs(candidates) do
		local color = hl_attr(c[1], c[2])
		if color then
			return color
		end
	end
	return default
end

---Pick black or white text depending on the background brightness
---@param bg number
---@return number
local function contrast_fg(bg)
	local r = math.floor(bg / 0x10000) % 256
	local g = math.floor(bg / 0x100) % 256
	local b = bg % 256
	local luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255
	return luminance > 0.5 and 0x000000 or 0xffffff
end

---Setup highlight groups for the tabline, derived from the current colorscheme
function M.setup()
	local function apply()
		-- Active tab: accent color from the theme
		local active_bg = pick({
			{ "TabLineSel", "bg" },
			{ "PmenuSel", "bg" },
			{ "Function", "fg" },
			{ "Title", "fg" },
			{ "DiagnosticWarn", "fg" },
		}, 0x268bd2)
		local active_fg = contrast_fg(active_bg)

		-- Inactive tab: subtle surface color from the theme
		local inactive_bg = pick({
			{ "TabLine", "bg" },
			{ "CursorLine", "bg" },
			{ "Pmenu", "bg" },
			{ "Visual", "bg" },
		}, 0x333333)
		local inactive_fg = pick({
			{ "TabLine", "fg" },
			{ "Comment", "fg" },
			{ "Normal", "fg" },
		}, contrast_fg(inactive_bg))

		vim.api.nvim_set_hl(0, "TabLineActive", {
			fg = active_fg,
			bg = active_bg,
			bold = true,
		})

		vim.api.nvim_set_hl(0, "TabLineInactive", {
			fg = inactive_fg,
			bg = inactive_bg,
		})

		-- Separators: tab color as foreground, transparent background
		vim.api.nvim_set_hl(0, "TabLineSepActive", {
			fg = active_bg,
			bg = "NONE",
		})

		vim.api.nvim_set_hl(0, "TabLineSepInactive", {
			fg = inactive_bg,
			bg = "NONE",
		})

		-- Fill area (transparent)
		vim.api.nvim_set_hl(0, "TabLineFill", {
			bg = "NONE",
		})
	end

	apply()

	-- Recompute whenever the colorscheme changes
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = vim.api.nvim_create_augroup("CustomTabline", { clear = true }),
		callback = apply,
	})
end

---Get file icon using MiniIcons with fallback
---@param filename string
---@return string icon, string hl
local function get_icon(filename)
	if _G.MiniIcons and _G.MiniIcons.get then
		return _G.MiniIcons.get("file", filename)
	end
	return "", "Normal"
end

---Get display name for a buffer
---@param bufnr number
---@return string name, string icon
local function get_buf_info(bufnr)
	local bufname = vim.api.nvim_buf_get_name(bufnr)
	local buftype = vim.bo[bufnr].buftype
	local filetype = vim.bo[bufnr].filetype

	-- Handle special buffer types
	if buftype == "terminal" then
		return "[Terminal]", ""
	end

	if filetype == "oil" then
		local dir = bufname:gsub("^oil://", "")
		dir = vim.fn.fnamemodify(dir, ":~")
		if #dir > MAX_NAME_LENGTH then
			dir = "…" .. dir:sub(-TRUNCATE_TO)
		end
		return dir, ""
	end

	if bufname == "" then
		return "[No Name]", ""
	end

	local filename = vim.fn.fnamemodify(bufname, ":t")
	local icon = get_icon(filename)

	-- Truncate long filenames
	if #filename > MAX_NAME_LENGTH then
		filename = filename:sub(1, TRUNCATE_TO) .. "…"
	end

	return filename, icon
end

---Render a single tab
---@param tabnr number
---@param is_active boolean
---@return string
local function render_tab(tabnr, is_active)
	local buflist = vim.fn.tabpagebuflist(tabnr)
	local winnr = vim.fn.tabpagewinnr(tabnr)
	local bufnr = buflist[winnr]

	if not bufnr then
		return ""
	end

	local filename, icon = get_buf_info(bufnr)
	local modified = vim.bo[bufnr].modified

	-- Build the tab content
	local title = "   " .. icon .. " " .. filename
	if modified then
		title = "   [+] " .. icon .. " " .. filename
	end
	title = title .. "   "

	-- Select highlight groups based on active state
	local tab_hl = is_active and "%#TabLineActive#" or "%#TabLineInactive#"
	local sep_hl = is_active and "%#TabLineSepActive#" or "%#TabLineSepInactive#"

	-- Build clickable tab with separators
	return string.format("%%%dT%s%s%s%s%s%s%%T", tabnr, sep_hl, SOLID_LEFT_ARROW, tab_hl, title, sep_hl, SOLID_RIGHT_ARROW)
end

---Render the complete tabline
---@return string
function M.render()
	local ok, result = pcall(function()
		local parts = {}
		local current_tab = vim.fn.tabpagenr()
		local tab_count = vim.fn.tabpagenr("$")

		for tabnr = 1, tab_count do
			parts[#parts + 1] = render_tab(tabnr, tabnr == current_tab)
		end

		return table.concat(parts) .. "%#TabLineFill#"
	end)

	if not ok then
		return "%#TabLineFill#"
	end
	return result
end

return M
