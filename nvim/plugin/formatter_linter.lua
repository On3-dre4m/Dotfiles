vim.pack.add({ { src = "https://github.com/stevearc/conform.nvim", name = "conform", version = "v9.1.0" } })

local conform = require("conform")
conform.setup({
	formatters_by_ft = {
		lua = { "stylua" },
		c = { "clang_format" },
		cpp = { "clang_format" },
		python = { "ruff_organize_imports", "ruff_format" },
		markdown = { "prettierd" },
		tex = { "latexindent" },
		json = { "prettierd" },
	},
	formatters = {
		clang_format = {
			prepend_args = {
				"--style=file",
				"--fallback-style=LLVM",
			},
		},
		latexindent = {
			prepend_args = {},
		},
	},
	-- format_on_save = {
	-- 	lsp_fallback = true,
	-- 	async = false,
	-- 	timeout_ms = 500,
	-- },
})

-- Another option to format specific filetypes
-- vim.api.nvim_create_autocmd("BufWritePre", {
-- 	pattern = { "*.lua", "*.py" },
-- 	callback = function(args)
-- 		require("conform").format({ bufnr = args.buf })
-- 	end,
-- })

vim.keymap.set("n", "<leader>mp", function()
	conform.format({
		lsp_fallback = true,
		async = false,
		timeout_ms = 500,
	})
end, { desc = "[F]ormat the code" })

-- "mfussenegger/nvim-lint",
-- event = {
--     "BufReadPre",
--     "BufNewFile",
-- },
-- config = function()
--     local lint = require("lint")
--     lint.linters_by_ft = {
--         c = { "cpplint" },
--         cpp = { "cpplint" },
--         cmake = { "cmakelint" },
--         python = { "ruff" },
--     }
--
--     require("lint").linters.cpplint.args = {
--         "--filter=-build/header_guard,-build/include,-build/include_order,-build/include_subdir,-build/include_what_you_use,-legal/copyright,-whitespace/blank_line,-whitespace/parens,-whitespace/comma,-whitespace/semicolon,-whitespace/line_length,-whitespace/braces,-whitespace/indent,-whitespace/operators,-whitespace/comments,-whitespace/tab,-readibility/alt_tokens,-readability/multiline_comment,-readability/todo",
--     }
--
--     require("lint").linters.cmakelint.args = {
--         "--quiet",
--         -- <- add new parameters here
--         "--linelength=90",
--     }
--
--     local lint_augroup = vim.api.nvim_create_augroup("lint", { clear = true })
--     vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "InsertLeave" }, {
--         group = lint_augroup,
--         callback = function()
--             lint.try_lint()
--         end,
--     })
--
--     vim.keymap.set("n", "<leader>L", function()
--         lint.try_lint()
--     end, { desc = "Trigger [L]inter for current file" })
-- end,
