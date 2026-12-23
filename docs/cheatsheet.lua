-- Sets up the nvim that `dothelp all` opens: colours, wrapping, `q` and fuzzy search.
-- The text comes from `keymaps.py text`; the patterns below follow its layout.

vim.bo.buftype = "nofile" -- text from stdin counts as modified; this lets :q work
vim.bo.modifiable = false
vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.laststatus = 0
vim.wo.number = false
vim.wo.signcolumn = "no"
vim.wo.wrap = true
vim.wo.linebreak = true
vim.wo.breakindent = true
vim.wo.breakindentopt = "column:26" -- TEXT_COL in keymaps.py

vim.keymap.set("n", "q", "<cmd>qa!<CR>", { buffer = true, nowait = true })

-- --clean leaves the plugins out, so add the few used here by path. A missing
-- theme leaves nvim's default colours; a missing Telescope leaves only `/`.
local function add_plugin(dir)
  local found = vim.fn.globpath(vim.fn.stdpath("data"), "site/pack/*/*/*/" .. dir, false, true)[1]
  if found then
    vim.opt.runtimepath:prepend((found:sub(1, -#dir - 2)))
  end
end
add_plugin("lua/catppuccin")
add_plugin("lua/plenary")
add_plugin("lua/telescope/builtin")
add_plugin("lua/fzf_lib.lua")
vim.opt.runtimepath:append(vim.fn.stdpath("config")) -- for config.tokens

-- Same key as <leader>f/ in the nvim config.
vim.keymap.set("n", "<Space>f/", function()
  local has_telescope, telescope = pcall(require, "telescope")
  if not has_telescope then
    vim.notify("Telescope is not installed; use / instead", vim.log.levels.WARN)
    return
  end
  pcall(telescope.load_extension, "fzf")
  require("telescope.builtin").current_buffer_fuzzy_find()
end, { buffer = true })

local ok, tokens = pcall(require, "config.tokens")
if ok then
  require("catppuccin").setup({ flavour = tokens.flavour, transparent_background = true })
  vim.cmd.colorscheme("catppuccin")
end

vim.cmd([[
  syntax clear
  syntax match DothelpHint /\%1l.*/
  syntax match DothelpNote /^ \{4,}.*/
  syntax match DothelpKeys /^  \S.\{-}\ze  /
  syntax match DothelpMode /\( \[\l\+\]\)\+$/
  syntax match DothelpGroup /^# .*/
  syntax match DothelpCard /^## .*/
]])

local function hl(name, color, link, bold)
  vim.api.nvim_set_hl(0, name, ok and { fg = color, bold = bold } or { link = link })
end
hl("DothelpHint", ok and tokens.text.muted, "Comment")
hl("DothelpNote", ok and tokens.text.muted, "Comment")
hl("DothelpKeys", ok and tokens.startpage.key, "Identifier")
hl("DothelpMode", ok and tokens.mode.visual, "Type")
hl("DothelpGroup", ok and tokens.text.accent, "Title", true)
hl("DothelpCard", ok and tokens.startpage.section, "Function", true)
