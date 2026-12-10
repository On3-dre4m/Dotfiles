-- Highlight yank
vim.api.nvim_create_autocmd("TextYankPost", {
	group = vim.api.nvim_create_augroup("hightlight_yank", { clear = true }),
	pattern = "*",
	desc = "Highlight selection on yank",
	callback = function()
		-- Will deprecated in Nvim 0.14
		-- vim.hl.on_yank({ timeout = 200, visual = true })
		vim.hl.hl_op({ timeout = 200, on_visual = true })
	end,
})

-- Restore cursor to file position in previous editing session
vim.api.nvim_create_autocmd("BufReadPost", {
	callback = function(args)
		local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
		local line_count = vim.api.nvim_buf_line_count(args.buf)
		if mark[1] > 0 and mark[1] <= line_count then
			vim.api.nvim_win_set_cursor(0, mark)
			vim.schedule(function()
				vim.cmd("normal! zz")
			end)
		end
	end,
})

-- Restore previous file location
vim.api.nvim_create_autocmd({ "BufWinLeave" }, {
	pattern = "?*",
	callback = function()
		vim.cmd([[silent! mkview 1]])
	end,
})
vim.api.nvim_create_autocmd({ "BufWinEnter" }, {
	pattern = "?*",
	callback = function()
		vim.cmd([[silent! loadview 1]])
	end,
})
