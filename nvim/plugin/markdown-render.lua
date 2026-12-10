vim.pack.add({ { src = "https://github.com/MeanderingProgrammer/render-markdown.nvim", name = "render-markdown", version = "v8.15.0" } })

require("render-markdown").setup({
	code = {
		width = "block",
		min_width = 45,
		border = "thick",
	},
	quote = { repeat_linebreak = true },
	win_options = {
		showbreak = {
			default = "",
			rendered = "  ",
		},
		breakindent = {
			default = false,
			rendered = true,
		},
		breakindentopt = {
			default = "",
			rendered = "",
		},
	},
	heading = { enabled = false },
})
