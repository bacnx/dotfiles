# Terminal Config (Linux)

## Requirements

- [Nerd Font (v3)](https://www.nerdfonts.com/)
- [win32yank](https://github.com/equalsraf/win32yank): the WSL2 clipboard bridge.
  Zsh, Neovim and tmux all reach it through `bin/clip`, so it is configured once.
```sh
curl -sLo /tmp/win32yank.zip https://github.com/equalsraf/win32yank/releases/latest/download/win32yank-x64.zip
unzip -p /tmp/win32yank.zip win32yank.exe | sudo tee /usr/local/bin/win32yank.exe > /dev/null
sudo chmod +x /usr/local/bin/win32yank.exe
```
> On a native X11/Wayland Linux box install `wl-clipboard` or `xclip` instead —
> `bin/clip` detects them and nothing else needs changing.

## Cheatsheet

`dothelp` searches every key binding in this config (Neovim, tmux, zsh, sway and
more) in an fzf table: type to filter, best match first, and `Enter` prints the
full entry. `dothelp all` opens the whole list in a read-only nvim instead: `/`
searches as in any file, `Space f /` searches fuzzily, `q` quits. Piped,
`dothelp` prints plain text, so `dothelp | grep tmux` works too. It needs
`python3` (3.11+), `fzf` and the `bin` package stowed.

In tmux, `prefix + ?` opens the same picker in a popup. There `Enter` also runs
the binding if it fits the pane: Neovim keys in nvim, shell commands at an empty
zsh prompt, tmux keys anywhere. Otherwise it shows the entry and why it did not run.

The bindings live in [`keymaps.toml`](keymaps.toml), which is read on every
`dothelp`. When you change a binding in a config, change that file in
the same commit. The pre-commit hook refuses a commit that touches binding
lines without it, and `dothelp check` lists nvim leader maps the file is
missing. Turn the hook on once per clone:

```sh
git config core.hooksPath .githooks
```

## Health check

`dothealth` checks that this machine runs the configs as intended: every Stow
link in place, the tools they call installed (at the versions they need), and
each config loading without errors: zsh, tmux (in a throwaway server), Neovim
(startup, treesitter parsers, `:checkhealth`), delta's bat theme cache,
starship, `keymaps.toml`, Claude Code, and sway/Hyprland when installed. Each
problem comes with the command that fixes it, and the exit status is 1 when a
check fails. `dothealth --fast` skips `:checkhealth`. Needs the `bin` package
stowed.

## Install

### Link configs

Each top-level folder is a [GNU Stow](https://www.gnu.org/software/stow/)
package that mirrors `$HOME`: `nvim/.config/nvim` links to `~/.config/nvim`,
`zsh/.zshrc` to `~/.zshrc`, and so on. Clone to `~/.dotfiles`; Stow's default
target is the repo's parent, so no `--target` is needed.

```sh
sudo apt install stow   # Arch: sudo pacman -S stow
cd ~/.dotfiles
# Stow links a whole folder when it doesn't exist yet. These folders get files
# written by other programs, so create them first and Stow links only our files.
mkdir -p ~/.config/herdr ~/.config/lazygit ~/.local/bin ~/.config/systemd/user
stow zsh commitizen bin nvim tmux git bat lazygit herdr starship claude
# Sway desktop (native Linux only)
stow sway waybar fuzzel mako swaylock alacritty fcitx5 chrome
# Hyprland desktop (native Linux only); hypr shares sway's scripts through
# links into sway/, so sway itself need not be stowed
mkdir -p ~/.config/hypr ~/.config/waybar ~/.config/qt6ct ~/.config/Kvantum
stow hypr qt waybar fuzzel mako alacritty fcitx5 chrome
```

`stow -n -v <package>` is a dry run; `stow -D <package>` removes its links, and
`stow -R <package>` re-links after adding or removing files in it. An existing
file in the way is reported as a conflict, never overwritten.

Notes on what the packages link:

- `herdr` links only `config.toml`: herdr writes logs, sockets and session
  state into `~/.config/herdr`.
- `claude` links `~/.claude/statusline.sh` (model, context, session and weekly
  limits); Claude Code keeps its own state in `~/.claude`. Turn it on in the
  untracked `~/.claude/settings.json`:
  ```json
  "statusLine": { "type": "command", "command": "~/.claude/statusline.sh" }
  ```
  It also links `~/.claude/mods/`, Claude Code mods that `.zshrc` loads into
  every session through `CLAUDE_CODE_PLUGIN_DIRS`. `diff-transparent` draws the
  `/diff` panel on the terminal's own background instead of a painted one.
  `plan-outline` adds `/plan-outline`, a pane that shows Claude's current plan
  (from plan mode or a plan draft) as a foldable outline.
  It also links `~/.claude/skills/english-coach/`, the skill that
  `~/.claude/CLAUDE.md` turns on for every chat reply (English sentences with
  Vietnamese translations, and one small English lesson per prompt).
- `sway` sets a different wallpaper each day: `scripts/wallpaper` picks one
  image per user and date from `~/Pictures/wallpapers` (at login and after
  midnight, via `wallpaper.service`/`.timer`). The images are not in this
  repo; a suggested set (about 800 MB):
  ```sh
  git clone --depth 1 https://github.com/orangci/walls-catppuccin-mocha ~/Pictures/wallpapers
  systemctl --user enable wallpaper.service wallpaper.timer
  ```
  Without the folder sway keeps its solid background colour.
- `git` holds the shared settings and the catppuccin delta theme. Git reads
  `~/.config/git/config` before `~/.gitconfig`, so keep machine-only settings
  (`[user]`, employer `[url]` rewrites, `includeIf` identities) in an untracked
  `~/.gitconfig`.
- `bat` holds the syntax theme that delta's catppuccin-mocha feature asks for.
  delta reads it from bat's cache, so rebuild it after stowing (Debian/Ubuntu
  name the binary `batcat`):
  ```sh
  batcat cache --build
  ```
- `zsh/.zshrc.local.example` is not linked (see `zsh/.stow-local-ignore`).
- `firefox` is not a Stow package: the profile folder has a random name. Its
  `userChrome.css` hides the tab strip, and the window buttons Firefox draws in
  it; tabs are picked from the **List all tabs** popup (`Ctrl+Shift+Tab`).
  `user.js` turns on the pref that loads the CSS and the one that binds that
  key. Link both into the profile that `about:support` → **Profile Folder**
  shows, then restart Firefox. The popup opens only while its button is
  visible, so move **Search and manage tabs** to the nav bar in
  Customize Toolbar.
  ```sh
  p=~/.config/mozilla/firefox/<profile>   # older installs: ~/.mozilla/firefox
  ln -s ~/.dotfiles/firefox/chrome "$p/chrome"
  ln -s ~/.dotfiles/firefox/user.js "$p/user.js"
  ```

### [Neovim (v0.12+)](https://neovim.io/)

Plugins are managed by the builtin `vim.pack` (requires v0.12), pinned in
`nvim/.config/nvim/nvim-pack-lock.json`. No plugin-manager bootstrap needed.


- [lazygit](https://github.com/jesseduffield/lazygit?tab=readme-ov-file#installation)
- [delta](https://github.com/dandavison/delta#installation) — the pager for git and lazygit
- [bat](https://github.com/sharkdp/bat#installation) — only its theme cache is used, for delta's syntax colors
- [ripgrep](https://github.com/BurntSushi/ripgrep?tab=readme-ov-file#installation)
- [fd](https://github.com/sharkdp/fd#installation) — Debian and Ubuntu install it as
  `fdfind`, which tools that shell out to `fd` (Telescope, for one) never find. A
  symlink fixes it for every process, where an alias would only work when typed:
```sh
ln -s "$(command -v fdfind)" ~/.local/bin/fd
```

### Zsh

No framework — `.zshrc` is plain zsh and works on both WSL and native Linux. It
feature-detects everything, so a missing tool degrades instead of erroring.

- [zsh](https://www.zsh.org/)
- [starship](https://starship.rs/guide/#step-1-install-starship) — prompt; its
  config lives in `starship.toml` here, so the prompt in the screenshots is what a
  fresh clone gets
- [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions/blob/master/INSTALL.md)
- [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting/blob/master/INSTALL.md)
- [zoxide](https://github.com/ajeetdsouza/zoxide#installation) — `cd` replacement

The two plugins are sourced from system paths; both the Debian
(`/usr/share/zsh-*/`) and Arch (`/usr/share/zsh/plugins/zsh-*/`) layouts are
probed, so distro packages are enough:

```sh
# Debian/Ubuntu
sudo apt install zsh-autosuggestions zsh-syntax-highlighting eza zoxide
# Arch
sudo pacman -S zsh-autosuggestions zsh-syntax-highlighting eza zoxide starship
```

**Completion** is initialised once, by `.zshrc`, after `fpath` is complete. That
needs `.zshenv` symlinked: Debian and Ubuntu run their own `compinit` from
`/etc/zsh/zshrc` before `~/.zshrc` is read, so completions added later never made
it into the dump. The dump is rebuilt at most once a day.

**Machine-local settings** go in `~/.zshrc.local` (sourced last, so it overrides)
and `~/.zshrc.local.pre` (sourced early, for PATH and `fpath` the feature detection
has to see). Neither is tracked — see `zsh/.zshrc.local.example` for which goes where.
Keeping work-only settings and installer-appended blocks there is what lets this
repo stay portable.

**Clipboard:** vi-mode `y`/`d`/`c`/`p` sync with the system clipboard through
`bin/clip`, the single entry point Neovim and tmux also use. It picks `win32yank`
on WSL, else `wl-copy` on Wayland, else `xclip`/`xsel` on X11, and `cmd | clip`
works as a standalone "copy this" command. On Arch install `wl-clipboard` or
`xclip`. Over ssh a copy also reaches the clipboard of the machine you are
typing on, through an OSC 52 escape sequence: inside tmux by
`tmux load-buffer -w`, outside it straight to the terminal (Neovim sends its
own). Your terminal must allow OSC 52 copy; Alacritty does by default.

### [Tmux](https://github.com/tmux/tmux/wiki)

Config lives at `tmux/.config/tmux/tmux.conf`, loaded from `~/.config/tmux/tmux.conf` (tmux 3.1+).
Prefix is `C-s`. Pane navigation is on `prefix + arrows`, resizing on `prefix + C-arrows`,
and vim-aware pane switching on bare `C-arrows`, which cross the Neovim/tmux boundary
transparently and work in copy-mode too. `hjkl` is deliberately left unbound in both
forms: it is a home-row run on QWERTY but four scattered keys on Colemak-DH, claiming
`C-hjkl` at the root costs `C-l` (clear-screen) in the shell, and `prefix + l` is worth
more as tmux's own `last-window`.

Plugins are managed by [TPM](https://github.com/tmux-plugins/tpm) — the status bar and
vim-tmux-navigator integration are hand-rolled in the config, so tmux is fully usable
before plugins are installed.

```sh
git clone https://github.com/tmux-plugins/tpm ~/.config/tmux/plugins/tpm
```
No plugins are used at the moment. After adding a `@plugin` line, press `prefix + I` in
tmux to install it.

- Sessions are not saved or restored: a tmux server restart starts clean.
- Sessions are auto-named after the current directory, but only when tmux named them
  itself — `tmux new -s <name>` keeps the name you gave it. New windows and splits name
  the *window*, not the session.
- `prefix + Space` opens the session picker; `prefix + w` shows the same tree with
  windows expanded.
- `prefix + r` reloads the config.

> `~/.config/tmux` is a symlink into this repo, so the live tmux config follows whichever
> branch is checked out — same as `~/.config/nvim`.

### Terminal

- [eza](https://github.com/eza-community/eza/blob/main/INSTALL.md)

### Sway (Wayland desktop)

A minimal Catppuccin Mocha desktop for native Linux: [sway](https://swaywm.org/)
with [waybar](https://github.com/Alexays/Waybar), the
[fuzzel](https://codeberg.org/dnkl/fuzzel) launcher,
[mako](https://github.com/emersion/mako) notifications and swaylock. It sits beside
another desktop: pick **Sway** in the display manager's session menu.

```sh
sudo pacman -S --needed sway swaybg swayidle swaylock waybar fuzzel mako grim slurp \
    xdg-desktop-portal-wlr network-manager-applet blueman polkit-gnome playerctl \
    wl-clipboard pavucontrol gtk-layer-shell python-gobject ttf-jetbrains-mono-nerd
```

- `$mod` is Super. `$mod+Return` terminal (Alacritty), `$mod+d`/`$mod+Space`
  launcher, `$mod+q` close, arrows focus / `Shift+arrows` move, `$mod+1..0`
  workspaces, `$mod+r` resize mode, `$mod+f` fullscreen, `$mod+Shift+space` float,
  `$mod+-` scratchpad, `$mod+Shift+l` lock, `$mod+n` dismiss notification,
  `$mod+Shift+c` reload, `$mod+Shift+e` exit.
- `Print` captures a region, `Shift+Print` the whole screen; both copy to the
  clipboard and save to `~/Pictures/Screenshots`.
- Idle: lock at 10 min, screens off at 15 min, lock before sleep; fullscreen
  windows inhibit it.
- Machine-specific outputs and inputs go in `~/.config/sway/config.d/*.conf`,
  which git ignores (e.g. `output HDMI-A-4 scale 1`); list devices with
  `swaymsg -t get_outputs` / `get_inputs`. The CPU temperature sensor
  (`coretemp`) in waybar is Intel-specific: check `sensors`.
- Clicking waybar's sound, ☀ or bell module opens a panel below it
  (`waybar/scripts/control.py`, GTK with gtk-layer-shell): volume and mute for
  speakers and microphone with a device picker, a brightness slider with
  presets, or past notifications with clear all and do not disturb. Click
  again, press Esc or click elsewhere to close it.
- Notifications pop up top-right (mako). The bell counts the ones not yet
  seen; right-click it for do not disturb (only urgent ones show),
  middle-click to dismiss what is on screen. The history lives in mako
  (`makoctl history`), so it is lost when mako restarts.
- Autostarted: mako, fcitx5, nm-applet, blueman-applet, polkit-gnome. Screen
  sharing goes through `xdg-desktop-portal-wlr`, which Arch's sway package already
  routes via `sway-portals.conf`.

### Vietnamese typing (fcitx5 + Lotus)

Both desktops autostart fcitx5; the `fcitx5` package sets its profile to US
keyboard plus [Lotus](https://github.com/LotusInputMethod/fcitx5-lotus), and
`Ctrl+Space` toggles between them (Telex by default; change it in
`fcitx5-lotus-settings`). Lotus types through a small root-side server, one per
user, that must be enabled once:

```sh
paru -S fcitx5-im fcitx5-lotus-bin
sudo systemctl enable --now fcitx5-lotus-server@$USER.service
```

Hyprland exports the IM variables for XWayland, Qt, SDL and GLFW apps; native
Wayland GTK apps need none. Electron apps want `--enable-wayland-ime`.
Google Chrome gets its flags from `chrome/.config/chrome-flags.conf`
(`stow chrome`): Wayland, with the IME on through text-input v3.

### Hyprland (Wayland desktop)

The same minimal Catppuccin Mocha desktop on [Hyprland](https://hypr.land/)
0.57+, configured in Lua (`hypr/.config/hypr/hyprland.lua`): rounded corners,
no borders (the focused window casts a faint black shadow), strong blur
behind the bar, launcher, notifications and alacritty, and short
fade/pop-in animations. It reuses waybar
with its own config (`waybar/hyprland.jsonc` + `hyprland.css`; sway's bar is
the default `config.jsonc` + `style.css`, kept separate and more minimal),
fuzzel, mako and alacritty, and sway's `wallpaper`, `powermenu` and
`screenshot` scripts, which check which compositor they run under. Pick
**Hyprland** in the display manager's session menu.

```sh
sudo pacman -Syu --needed hyprland xdg-desktop-portal-hyprland hyprlock hypridle \
    hyprpaper hyprcursor brightnessctl ddcutil cliphist nwg-look papirus-icon-theme qt6ct kvantum \
    udiskie
paru -S --needed catppuccin-gtk-theme-mocha catppuccin-cursors-mocha \
    papirus-folders-catppuccin-git kvantum-theme-catppuccin-git
sudo papirus-folders -C cat-mocha-mauve --theme Papirus-Dark   # mauve folders
```

- Keys follow sway's (see `dothelp`). New ones: `Super+c` clipboard history,
  `Super+w` tabs (a group), `Super+Shift+f` maximize, `Super+scroll` workspaces.
- Canvas (`Super+g`, `canvas.lua`): sway's wide-gaps mode as a Lua layout, so
  no watcher process. Margins follow the screen's shape (an ultrawide gets a
  narrower centre, a portrait screen stacks) and the number of columns; up to
  3 columns, more windows stack in the last. `Super+Ctrl+Left/Right` narrower /
  wider; `Super+Shift+arrows` reorder. On by default: every workspace opens in
  canvas, and `Super+g` turns it off for one until that workspace closes.
  Off is tile (`lua:tile`, also in `canvas.lua`), not dwindle: the same
  halving splits with normal gaps, but over canvas's window order, so
  switching back and forth never reshuffles the windows (dwindle put the
  focused one last). `Super+e` flips a split, `Super+b`/`v` open the next
  window right of / below the focused one. The order survives config reloads.
- Theme: GTK apps get `catppuccin-mocha-mauve-standard+default` through
  `gsettings` at each login, Qt apps the Kvantum theme through qt6ct (the `qt`
  package), cursors `catppuccin-mocha-mauve-cursors`.
- Wallpaper: `scripts/wallpaper` through hyprpaper, at login and every 10 min
  (it changes only when the date does). Same folder as sway.
- Brightness (`waybar/scripts/brightness.sh`): a laptop backlight through
  brightnessctl, else external monitors over DDC/CI (the HDMI/DP cable)
  through ddcutil. Brightness keys or `Super+F1/F2`, or scroll or click the ☀
  module in waybar. ddcutil needs the `i2c-dev` module loaded (`lsmod | grep i2c_dev`;
  if missing, `echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf`) and
  the monitor's DDC/CI switched on in its own menu. Sway uses the same keys.
- USB drives mount by themselves at `/run/media/$USER/<label>` (udiskie,
  autostarted, with a mako notification and no tray icon). Without it
  nothing mounts them, since Hyprland has no desktop daemon for that.
- Idle (hypridle): lock at 10 min, screens off at 15 min, lock before sleep;
  fullscreen windows hold it off. Lock screen: hyprlock.
- Machine-specific monitors and devices go in `~/.config/hypr/local.lua`, which
  git ignores (e.g. `hl.monitor({ output = "HDMI-A-4", mode = "preferred",
  position = "0x0", scale = 1 })`); list them with `hyprctl monitors` / `devices`.
- Check the config without logging in:
  `Hyprland --verify-config -c ~/.config/hypr/hyprland.lua`.

### [Commitizen](https://github.com/commitizen/cz-cli)
```shell
npm install commitizen -g
npm install -g cz-conventional-changelog
```
