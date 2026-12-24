require("mason").setup()

-- Tell all LSP servers the client supports rich completions (snippets, resolve, etc.)
-- This must run before mason-lspconfig starts any server.
local capabilities = vim.lsp.protocol.make_client_capabilities()
capabilities.textDocument.completion.completionItem.snippetSupport = true
capabilities.textDocument.completion.completionItem.resolveSupport = {
  properties = { "documentation", "detail", "additionalTextEdits" },
}
vim.lsp.config("*", { capabilities = capabilities })

vim.lsp.config("gopls", {
  settings = {
    gopls = {
      hoverKind      = "FullDocumentation",
      importShortcut = "Both",
      linksInHover   = true,
      directoryFilters = { "-.git" },
    },
  },
})

-- ESLint runs as a linter only. `format = true` (the lspconfig default) makes the
-- server advertise document formatting, which would put it in competition with
-- conform for js/ts buffers; formatting is biome's or prettier's job here.
--
-- No gating needed beyond this: the server's own root_dir returns nil unless it
-- finds an .eslintrc*/eslint.config.* above the file, so eslint simply never
-- attaches in a repo that isn't using it.
vim.lsp.config("eslint", {
  settings = { format = false },
})

-- styled-components: a tsserver plugin that gives CSS completion, hover and
-- diagnostics inside styled.div`...`, css`...`, keyframes`...` and
-- createGlobalStyle`...`. Mason does not package it, so npm installs it into its
-- own directory, once; delete that directory to get a newer version.
local styled_plugin = "@styled/typescript-styled-plugin"
local styled_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "ts-plugins")

vim.lsp.config("ts_ls", {
  init_options = {
    plugins = { { name = styled_plugin, location = styled_dir } },
  },
})

if not vim.uv.fs_stat(vim.fs.joinpath(styled_dir, "node_modules", styled_plugin))
  and vim.fn.executable("npm") == 1 then
  vim.system(
    { "npm", "install", "--prefix", styled_dir, "--no-audit", "--no-fund", styled_plugin },
    {},
    vim.schedule_wrap(function(out)
      if out.code == 0 then
        vim.notify("Installed " .. styled_plugin .. "; restart nvim to load it")
      else
        vim.notify("Installing " .. styled_plugin .. " failed:\n" .. out.stderr, vim.log.levels.ERROR)
      end
    end)
  )
end

require("mason-lspconfig").setup({
  ensure_installed = { "lua_ls", "ts_ls", "gopls", "eslint", "rust_analyzer" },
  automatic_enable = true,
})

-- Auto-install formatters (non-LSP tools) via Mason registry
local mr = require("mason-registry")
local formatters = { "stylua", "ruff", "black", "biome", "prettier", "shfmt", "taplo" }
mr.refresh(function()
  for _, name in ipairs(formatters) do
    local ok, pkg = pcall(mr.get_package, name)
    if ok and not pkg:is_installed() then
      pkg:install()
    end
  end
end)

-- Float options go to vim.lsp.buf.hover/signature_help directly: since 0.11
-- those no longer read vim.lsp.handlers[...], so overriding the handlers has no
-- effect. The border comes from 'winborder' (config/options.lua).
local function hover()
  vim.lsp.buf.hover({
    title      = " Documentation",
    title_pos  = "center",
    max_width  = 80,
    max_height = 20,
    focusable  = true,
  })
end

local function signature_help()
  vim.lsp.buf.signature_help({
    title     = " Signature",
    title_pos = "center",
    focusable = false,
  })
end

-- vim.lsp.buf records the tagstack entry only on its single-result path, and
-- references never does at all -- so any jump that lands in the quickfix list
-- leaves <C-t> with nothing to pop. Supplying on_list takes over result
-- handling completely (vim.lsp.buf returns as soon as it has called us), so it
-- has to cover both shapes: record the entry, then jump or list.
local function tagstack_on_list()
  -- Captured at keypress rather than inside the callback: on_list runs on the
  -- async response, by which time the cursor may have moved off the symbol.
  local win = vim.api.nvim_get_current_win()
  local from = vim.fn.getpos(".")
  from[1] = vim.api.nvim_get_current_buf()
  local tagname = vim.fn.expand("<cword>")

  return function(list)
    vim.api.nvim_win_call(win, function()
      vim.cmd("normal! m'") -- jumplist, for <C-o>
    end)
    vim.fn.settagstack(vim.fn.win_getid(win), {
      items = { { tagname = tagname, from = from } },
    }, "t")

    if #list.items == 1 then
      local item = list.items[1]
      local b = item.bufnr or vim.fn.bufadd(item.filename)
      vim.bo[b].buflisted = true
      vim.api.nvim_win_set_buf(win, b)
      vim.api.nvim_win_set_cursor(win, { item.lnum, item.col - 1 })
      vim.api.nvim_win_call(win, function()
        vim.cmd("normal! zv") -- open folds over the target
      end)
    else
      vim.fn.setqflist({}, " ", { title = list.title, items = list.items })
      vim.cmd("botright copen")
    end
  end
end

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local buf = args.buf
    -- Hover lives on K, not <C-k>: a buffer-local <C-k> would shadow the global
    -- TmuxNavigateUp mapping in every LSP-attached buffer.
    vim.keymap.set("n", "K",        hover,                       { buffer = buf, desc = "LSP hover" })
    vim.keymap.set("i", "<M-s>",    signature_help,              { buffer = buf, desc = "LSP signature help" })
    -- These four use the vim API rather than telescope's LSP pickers. Those
    -- pickers run server results through defaults.file_ignore_patterns, where
    -- 'node_modules/' drops every hit in a dependency: gd reported "No LSP
    -- Definitions found" as though the server had returned nothing, and gr
    -- quietly thinned the reference list with no indication it had.
    -- tagstack_on_list keeps <C-t> working whichever way the results land.
    vim.keymap.set("n", "gd", function()
      vim.lsp.buf.definition({ on_list = tagstack_on_list() })
    end, { buffer = buf, desc = "Go to definition" })
    vim.keymap.set("n", "gi", function()
      vim.lsp.buf.implementation({ on_list = tagstack_on_list() })
    end, { buffer = buf, desc = "Go to implementation" })
    vim.keymap.set("n", "gr", function()
      vim.lsp.buf.references(nil, { on_list = tagstack_on_list() })
    end, { buffer = buf, desc = "Go to references" })
    vim.keymap.set("n", "gD", function()
      vim.lsp.buf.declaration({ on_list = tagstack_on_list() })
    end, { buffer = buf, desc = "Go to declaration" })

    -- LspEslintFixAll is a buffer command created by eslint's own on_attach, so
    -- only bind it on buffers where eslint is the client that just attached.
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if client and client.name == "eslint" then
      vim.keymap.set("n", "<leader>ce", "<cmd>LspEslintFixAll<cr>",
        { buffer = buf, desc = "ESLint fix all" })
    end
  end,
})
