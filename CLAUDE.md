# Dotfiles

## Key bindings and the cheatsheet

`keymaps.toml` is the single source of the `dothelp` cheatsheet.
Whenever you add, change or remove a key binding in any config — nvim
(`vim.keymap.set`, plugin `keymaps`/`keys` tables), tmux `bind`, zsh `bindkey`
or `alias`, sway `bindsym`, lazygit `key:` — update `keymaps.toml` in the same
change, following the format and the "Adding a row" steps in its header. Then
run `dothelp check`, which validates the file and lists nvim leader maps it lacks.

A new row must be findable by someone who forgot the key: add `tags` for the
synonyms its description lacks.

The pre-commit hook (`.githooks/pre-commit`) blocks a commit that changes
binding lines without staging `keymaps.toml`. Do not bypass it with
`--no-verify` unless the user says the binding should stay off the cheatsheet.

## Desktop style

`STYLE.md` defines how the desktop looks: colours and what each one means,
the font, transparency, corner radii, borders, spacing, placement and motion.
Before you add or change anything visible on the desktop — Hyprland or sway
config, waybar modules, CSS or panels, fuzzel, mako, hyprlock, alacritty,
GTK/Qt themes, or a new popup or tool — read `STYLE.md` and follow it.
If a change needs something the guide does not cover, or has to break one of
its rules, say so and update `STYLE.md` in the same change.

Waybar has a separate bar per compositor: sway uses the default
`waybar/config.jsonc` + `style.css`, Hyprland uses `hyprland.jsonc` +
`hyprland.css`. When the user asks to change waybar, check the running
session (`$XDG_CURRENT_DESKTOP`) and change only that compositor's pair;
in sway, never touch the Hyprland files unless asked.

## Language

Everything in this repo is written in English: code, comments, docs,
commit messages and the `keymaps.toml` descriptions. Chat with the user
follows its own rules; it does not change the language of files. The one
exception is the `english-coach` skill, whose Vietnamese examples are its content.
