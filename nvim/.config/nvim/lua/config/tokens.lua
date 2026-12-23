-- Semantic design tokens: what each color is *for*. Catppuccin's palette is the
-- primitive layer, so no hex lives here; plugin configs read these roles and
-- never the palette directly. get_palette works before catppuccin.setup().
local flavour = "mocha"
local p = require("catppuccin.palettes").get_palette(flavour)

return {
  flavour = flavour,
  text = { accent = p.lavender, muted = p.overlay1 },
  mode = { normal = p.blue, insert = p.green, visual = p.mauve, replace = p.red, command = p.peach },
  git = { added = p.green, changed = p.yellow, removed = p.red },
  diag = { error = p.red, warn = p.yellow, info = p.sky, hint = p.teal },
  -- The start page logo fades top to bottom; keys stand out from the labels.
  startpage = {
    header = { p.sapphire, p.blue, p.blue, p.lavender, p.lavender, p.mauve },
    section = p.blue,
    key = p.peach,
  },
  -- diag has LazyVim's icons. All are written as escapes: pasting the raw Nerd
  -- Font glyphs has dropped them to plain spaces before.
  icons = {
    diag = { error = "\u{f057}", warn = "\u{f071}", info = "\u{f05a}", hint = "\u{f0eb}" },
    -- Material's filled boxes, shared with git/config (delta) and starship.toml.
    -- The keys are the names telescope's git_icons uses.
    git = {
      added = "\u{f0416}",
      changed = "\u{f03ec}",
      deleted = "\u{f0375}",
      renamed = "\u{f06c2}",
      untracked = "\u{f078b}",
      unmerged = "\u{f0027}",
    },
  },
}
