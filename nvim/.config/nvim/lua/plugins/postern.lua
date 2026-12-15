-- `postern lsp`: completion, hover and diagnostics from the real schema, and
-- running SQL through Postern (policy, approval, audit) from a .sql buffer.
--
-- The files come from `sudo dist/install.sh` in the postern repo. Pick the
-- connection in the file itself:
--
--   -- postern: app-dev
--   SELECT ...
--
-- Run the statement under the cursor with `grx` (code lens) or :PosternRun.
local dir = "/usr/share/postern/nvim"
if vim.fn.isdirectory(dir) == 0 or vim.fn.executable("postern") == 0 then
  return
end

vim.opt.runtimepath:append(dir)

vim.lsp.config("postern", {
  init_options = {
    postern = {
      -- Default connection per path glob (relative to the workspace root);
      -- the longest glob wins and a `-- postern:` line overrides it.
      connections = {
        -- ["migrations/**/*.sql"] = "app-dev",
      },
    },
  },
})

vim.lsp.enable("postern")
