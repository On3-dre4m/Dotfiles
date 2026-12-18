vim.pack.add({ { src = "https://github.com/lewis6991/gitsigns.nvim", name = "gitsigns", version = "v2.1.0" } })
vim.pack.add({ { src = "https://github.com/esmuellert/codediff.nvim", name = "codediff", version = "v4.0.8" } })
-- 		"lewis6991/gitsigns.nvim",
require("gitsigns").setup({
	-- See `:help gitsigns.txt`
	signs = {
		add = { text = "+" },
		change = { text = "~" },
		delete = { text = "_" },
		topdelete = { text = "‾" },
		changedelete = { text = "~" },
	},

	signs_staged = {
		add = { text = "+" },
		change = { text = "~" },
		delete = { text = "_" },
		topdelete = { text = "‾" },
		changedelete = { text = "~" },
	},

	current_line_blame = true,
	current_line_blame_opts = {
		virt_text = true,
		virt_text_pos = "eol", -- 'eol' | 'overlay' | 'right_align'
		delay = 1000,
		ignore_whitespace = false,
		virt_text_priority = 100,
		use_focus = true,
	},

	on_attach = function(bufnr)
		local gitsigns = require("gitsigns")
		local function map(mode, l, r, opts)
			opts = opts or {}
			opts.buffer = bufnr
			vim.keymap.set(mode, l, r, opts)
		end

		-- Navigation
		map("n", "]h", function()
			if vim.wo.diff then
				vim.cmd.normal({ "]h", bang = true })
			else
				gitsigns.nav_hunk("next")
			end
		end)

		map("n", "[h", function()
			if vim.wo.diff then
				vim.cmd.normal({ "[h", bang = true })
			else
				gitsigns.nav_hunk("prev")
			end
		end)

		-- Actions
		-- Hunk Staging (toggle mode)
		map("n", "<leader>gh", function()
			gitsigns.stage_hunk()
		end, { silent = true, desc = "Toggle Stage [H]unk" })

		map("n", "<leader>gs", function()
			local gs = require("gitsigns")
			if #(gs.get_hunks() or {}) > 0 then
				gs.stage_buffer()
			else
				gs.reset_buffer_index()
			end
		end, { silent = true, desc = "Toggle [S]tage Buffer" })

		map("n", "<leader>gr", gitsigns.reset_hunk)
		map("n", "<leader>gR", gitsigns.reset_buffer)

		map("n", "<leader>gp", gitsigns.preview_hunk, { silent = true, desc = "Gitsigns [P]review HUNK" })
		map("n", "<leader>gi", gitsigns.preview_hunk_inline, { silent = true, desc = "Gitsigns [P]review inline HUNK" })

		-- Toggles
		map("n", "<leader>gtd", gitsigns.toggle_deleted, { silent = true, desc = "Gitsigns [T]oggle Deleted" })
		map("n", "<leader>gtl", gitsigns.toggle_linehl, { silent = true, desc = "Gitsigns [T]oggle Line" })
		map("n", "<leader>gtw", gitsigns.toggle_word_diff, { silent = true, desc = "Gitsigns [T]oggle Word Diff" })
		map("n", "<leader>gts", gitsigns.toggle_signs, { silent = true, desc = "Gitsigns [T]oggle Word Diff" })
	end,
})

require("codediff").setup({
	explorer = {
		width = 50,
		auto_open_on_cursor = true,
		view_mode = "tree", -- "list" or "tree"
		line_stats = {
			enabled = true,
		},
	},
	diff = {
		compact = true,
		compact_context_lines = 8,
		-- compact_sync_folds = true, -- open/close folds in both panes together
	},
	keymaps = {
		view = {},
	},
})

vim.keymap.set("n", "<leader>dv", "<cmd>CodeDiff<cr>", { desc = "Toggle CodeDiff" })
vim.keymap.set("n", "<leader>dh", "<cmd>CodeDiff history %<cr>", { desc = "File history" })
vim.keymap.set("n", "<leader>dH", "<cmd>CodeDiff history<cr>", { desc = "File history (repo)" })
