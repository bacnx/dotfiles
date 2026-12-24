local t = require("config.tokens")
local theme = require("lualine.themes.auto")
local muted_bg = theme.normal.c.bg

for _, mode in ipairs({ "normal", "insert", "visual", "replace", "command", "inactive" }) do
  if theme[mode] and theme[mode].c then
    theme[mode].c = vim.tbl_extend("force", theme[mode].c, { fg = t.text.muted, bg = muted_bg })
  end
end

-- In a codediff tab the left pane shows a codediff:// buffer, so both diff
-- panes take the path from the session instead (relative to the git root), plus
-- the revision that side shows. Both panes need a winbar, or none: a winbar on
-- one side only would push its lines a row below the other side's.
local function codediff_side()
  local lifecycle = package.loaded["codediff.ui.lifecycle"]
  local sess = lifecycle and lifecycle.get_session(vim.api.nvim_get_current_tabpage())
  if not sess then
    return nil
  end
  local win = vim.api.nvim_get_current_win()
  local side = (win == sess.original_win and "original") or (win == sess.modified_win and "modified") or nil
  if not side then
    return nil
  end
  -- An added or deleted file has a path on one side only.
  local path = sess[side] or sess[side == "original" and "modified" or "original"]
  return { path = path and path.relative or vim.fn.expand("%:~:."), revision = sess[side .. "_revision"] }
end
local function in_codediff()
  return codediff_side() ~= nil
end
local function not_in_codediff()
  return not in_codediff()
end

local function revision_label(revision)
  if revision == nil or revision == "WORKING" then
    return "working"
  elseif revision == "STAGED" then
    return "staged"
  elseif revision:match("^%x+$") and #revision >= 40 then
    return revision:sub(1, 7)
  end
  return revision
end

-- The winbar path is two components so only the file name stands out. The
-- leading space lives in the dir part, which is never empty, so a file in the
-- cwd root still gets padding.
local winbar_dir = {
  function()
    local side = codediff_side()
    local dir = vim.fn.fnamemodify(side and side.path or vim.fn.expand("%:~:."), ":h")
    return " " .. ((dir == "." or dir == "") and "" or dir .. "/")
  end,
  padding = 0,
}
local function winbar_name(color)
  return { "filename", path = 0, cond = not_in_codediff, padding = { left = 0, right = 1 }, color = color }
end
local function winbar_diff_name(color)
  return {
    function()
      return vim.fn.fnamemodify(codediff_side().path, ":t")
    end,
    cond = in_codediff,
    padding = { left = 0, right = 1 },
    color = color,
  }
end
local winbar_revision = {
  function()
    return revision_label(codediff_side().revision)
  end,
  cond = in_codediff,
}
-- Label files git does not track. gitsigns skips ignored files, so without this
-- they look like clean tracked ones. Tracked files get no label: the diff counts
-- cover them. Git runs in the background and the result is cached per buffer.
local git_labels = { ["!!"] = "ignored", ["??"] = "untracked" }
local winbar_git_label = {
  function()
    return vim.b.git_label
  end,
  cond = function()
    return vim.b.git_label ~= nil and not_in_codediff()
  end,
}
local function update_git_label(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local name = vim.api.nvim_buf_get_name(buf)
  -- Resolve symlinks: stowed configs live in a repo their link path is not in.
  local path = name ~= "" and vim.uv.fs_realpath(name)
  if not path then
    vim.b[buf].git_label = nil
    return
  end
  vim.system({
    "git",
    "--no-optional-locks",
    "--literal-pathspecs", -- names like [id].tsx are not globs
    "-C",
    vim.fs.dirname(path),
    "status",
    "--porcelain",
    "--ignored",
    "--untracked-files=normal",
    "--",
    path,
  }, { text = true }, function(res)
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      local label = res.code == 0 and git_labels[res.stdout:sub(1, 2)] or nil
      if vim.b[buf].git_label ~= label then
        vim.b[buf].git_label = label
        require("lualine").refresh({ scope = "all", place = { "winbar" } })
      end
    end)
  end)
end
vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "FocusGained" }, {
  group = vim.api.nvim_create_augroup("winbar_git_label", { clear = true }),
  callback = function(args)
    -- FocusGained reports no useful buffer; refresh every visible one.
    if args.event == "FocusGained" then
      local seen = {}
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local buf = vim.api.nvim_win_get_buf(win)
        if not seen[buf] then
          seen[buf] = true
          update_git_label(buf)
        end
      end
    else
      update_git_label(args.buf)
    end
  end,
})

-- Same git tokens as the gitsigns column (see colorscheme.lua). The counts come
-- from gitsigns rather than lualine's own `git diff`, so they follow unsaved
-- edits and an untracked file shows every line as added. lualine builds each
-- window's winbar inside that window, so vim.b is its buffer.
local winbar_diff = {
  "diff",
  source = function()
    local s = vim.b.gitsigns_status_dict
    if s then
      return { added = s.added, modified = s.changed, removed = s.removed }
    end
  end,
  symbols = {
    added = t.icons.git.added .. " ",
    modified = t.icons.git.changed .. " ",
    removed = t.icons.git.deleted .. " ",
  },
  diff_color = {
    added = { fg = t.git.added },
    modified = { fg = t.git.changed },
    removed = { fg = t.git.removed },
  },
}

-- Class, function or config key around the cursor. The path matters more, so in a narrow
-- split this keeps to 40% of the width.
local winbar_scope = {
  function()
    local label = require("config.scope").label(math.floor(vim.api.nvim_win_get_width(0) * 0.4))
    return (label:gsub("%%", "%%%%"))
  end,
  cond = not_in_codediff,
}

-- Text colour that follows the vim mode, using catppuccin's own lualine
-- mapping (normal blue, insert green, visual mauve, ...) but as fg only, so
-- the bar keeps its muted background.
local mode_fg = {
  n = t.mode.normal,
  i = t.mode.insert,
  t = t.mode.insert,
  c = t.mode.command,
  v = t.mode.visual,
  V = t.mode.visual,
  ["\22"] = t.mode.visual, -- <C-v> blockwise visual
  s = t.mode.visual,
  S = t.mode.visual,
  ["\19"] = t.mode.visual, -- <C-s> blockwise select
  R = t.mode.replace,
}
local function mode_color()
  return { fg = mode_fg[vim.api.nvim_get_mode().mode:sub(1, 1)] or t.mode.normal, gui = "bold" }
end

-- cmdheight=0 (see options.lua) leaves no row for "recording @q", so the
-- statusline shows it. lualine's refresh events don't cover macros, and
-- reg_recording() is still set during RecordingLeave, hence the schedule.
local recording = {
  function()
    return "recording @" .. vim.fn.reg_recording()
  end,
  cond = function()
    return vim.fn.reg_recording() ~= ""
  end,
  color = { fg = t.mode.replace, gui = "bold" },
}
vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave" }, {
  group = vim.api.nvim_create_augroup("lualine_recording", { clear = true }),
  callback = function()
    vim.schedule(function()
      require("lualine").refresh({ place = { "statusline" } })
    end)
  end,
})

require("lualine").setup({
  options = {
    icons_enabled = false,
    theme = theme,
    component_separators = "",
    globalstatus = true, -- one bar for all splits (laststatus=3, see options.lua)
    disabled_filetypes = {
      winbar = { "codediff-explorer", "codediff-history", "codediff-help", "startpage" },
    },
  },
  sections = {
    lualine_a = {},
    lualine_b = {},
    lualine_c = {
      { "mode", color = mode_color },
      "branch",
      recording,
    },
    lualine_x = {
      -- Pending keys ('showcmdloc' = statusline) and the [3/10] search count,
      -- which ui2 drops when cmdheight is 0. In the cmdline, showcmd would only
      -- echo the : or / that opened it.
      {
        "%S",
        cond = function()
          return vim.fn.mode() ~= "c"
        end,
      },
      "searchcount",
      {
        "diagnostics",
        symbols = {
          error = t.icons.diag.error .. " ",
          warn = t.icons.diag.warn .. " ",
          info = t.icons.diag.info .. " ",
          hint = t.icons.diag.hint .. " ",
        },
        diagnostics_color = {
          error = { fg = t.diag.error },
          warn = { fg = t.diag.warn },
          info = { fg = t.diag.info },
          hint = { fg = t.diag.hint },
        },
        update_in_insert = false,
      },
      "lsp_status",
      "encoding",
      "progress",
      { "location", color = mode_color },
    },
    lualine_y = {},
    lualine_z = {},
  },
  winbar = {
    -- The accent makes the focused window's file name pop.
    lualine_c = {
      winbar_dir,
      winbar_name({ fg = t.text.accent, gui = "bold" }),
      winbar_diff_name({ fg = t.text.accent, gui = "bold" }),
      winbar_revision,
      winbar_git_label,
      winbar_diff,
    },
    lualine_x = { winbar_scope },
  },
  inactive_winbar = {
    lualine_c = { winbar_dir, winbar_name(), winbar_diff_name(), winbar_revision, winbar_git_label, winbar_diff },
    lualine_x = { winbar_scope },
  },
})
