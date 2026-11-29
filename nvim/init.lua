if vim.loader then
	vim.loader.enable()
end

-- NOTE: Here is where you install your plugins.

require("vim-options")
require("vim-options-filetype-based")
require("vim-keymaps")
require("vim-autocmds")
require("vim-usercmds")

require("myplugins.Minimal.floater")
require("myplugins.Minimal.statusline").setup()

require("utils.tabline").setup()
vim.o.tabline = "%!v:lua.require('utils.tabline').render()"
