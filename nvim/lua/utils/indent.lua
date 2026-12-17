local M = {}

local set = vim.opt_local

function M.set(width)
	set.tabstop = width
	set.shiftwidth = width
	set.softtabstop = width
end

return M
