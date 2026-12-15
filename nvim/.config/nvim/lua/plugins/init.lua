-- vim.pack has no build step, so compile telescope-fzf-native's C sorter here.
-- It must be registered before vim.pack.add() to see the first install, and it
-- waits so the library exists before telescope loads the extension.
vim.api.nvim_create_autocmd("PackChanged", {
  callback = function(ev)
    local kind = ev.data.kind
    if ev.data.spec.name == "telescope-fzf-native.nvim" and (kind == "install" or kind == "update") then
      vim.system({ "make" }, { cwd = ev.data.path }):wait()
    end
  end,
})

vim.pack.add({
  "https://github.com/neovim/nvim-lspconfig",
  "https://github.com/mason-org/mason.nvim",
  "https://github.com/mason-org/mason-lspconfig.nvim",
  { src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
  "https://github.com/stevearc/conform.nvim",

  "https://github.com/nvim-lua/plenary.nvim",
  "https://github.com/nvim-telescope/telescope.nvim",
  "https://github.com/nvim-telescope/telescope-file-browser.nvim",
  "https://github.com/nvim-telescope/telescope-fzf-native.nvim",

  "https://github.com/christoomey/vim-tmux-navigator",

  "https://github.com/catppuccin/nvim",
  "https://github.com/nvim-tree/nvim-web-devicons", -- file icons (codediff explorer, telescope, trouble)

  "https://github.com/NMAC427/guess-indent.nvim",
  "https://github.com/m4xshen/autoclose.nvim",

  "https://github.com/lewis6991/gitsigns.nvim",
  "https://github.com/esmuellert/codediff.nvim",

  "https://github.com/nvim-lualine/lualine.nvim",
  "https://github.com/folke/trouble.nvim",
  "https://github.com/MeanderingProgrammer/render-markdown.nvim",

  -- Workflow plugins carried over from the previous lazy.nvim config.
  -- vim-test and code_runner both dispatch into a tmux pane via vimux.
  "https://github.com/vim-test/vim-test",
  "https://github.com/preservim/vimux",
  "https://github.com/CRAG666/code_runner.nvim",
  "https://github.com/rmagatti/auto-session",

  -- Deferred: packadd'd on first <leader>gg press (see plugins/lazygit.lua)
  { src = "https://github.com/kdheepak/lazygit.nvim", load = false },
})

require("plugins.lsp")
require("plugins.postern")
require("plugins.diagnostics")
require("plugins.formatter")
require("plugins.telescope")
require("plugins.colorscheme")
require("plugins.notify")
require("plugins.gitsigns")
require("plugins.codediff")
require("plugins.treesitter")
require("plugins.ui")
require("plugins.tmux-nav")
require("plugins.trouble")
require("plugins.markdown")
require("plugins.lazygit")
require("plugins.test")
require("plugins.runner")
require("plugins.session")

require("plugins.startpage")
require("guess-indent").setup({ auto_cmd = true })
require("autoclose").setup()

-- <CR> in the completion menu accepts the selected item, or the first one when
-- none is selected yet (noselect). With the menu closed it falls through to
-- autoclose's <CR>, which splits a pair like {|} over three lines.
local autoclose_cr = vim.fn.maparg("<CR>", "i", false, true).callback
vim.keymap.set("i", "<CR>", function()
  if vim.fn.pumvisible() == 1 then
    return vim.fn.complete_info({ "selected" }).selected == -1 and "<C-n><C-y>" or "<C-y>"
  end
  return autoclose_cr and autoclose_cr() or "<CR>"
end, { expr = true, desc = "Accept completion, else newline" })
