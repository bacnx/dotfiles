# Desktop style

The look of the Hyprland desktop and everything drawn on it: waybar and its
panels, fuzzel, mako, hyprlock, alacritty, GTK/Qt themes. Sway shares the same
bar, launcher, notifications and terminal, so it follows these rules too.
Anything new should look like it was always part of this set.

The short version: **Catppuccin Mocha, one font, frosted glass, rounded corners,
no borders on windows, quiet motion.** The wallpaper shows through, and colour
marks meaning, never decoration.

## Colour

Catppuccin Mocha only (<https://github.com/catppuccin/catppuccin>). No other
hues, no gradients, no pure white or black text.

| Name     | Hex       | Role                                                       |
|----------|-----------|------------------------------------------------------------|
| base     | `#1e1e2e` | Every surface background (with alpha, see Glass)           |
| mantle   | `#181825` | Tooltips, a surface sitting on another                     |
| crust    | `#11111b` | Text on a filled accent (Hyprland's active group tab)      |
| surface0 | `#313244` | Slider troughs, chips, input fields                        |
| surface1 | `#45475a` | Selection, a hovered chip                                  |
| overlay0 | `#6c7086` | Muted, disabled, placeholder, hint text                    |
| subtext0 | `#a6adc8` | Secondary text: values, dates, unfocused titles            |
| text     | `#cdd6f4` | Primary text; at 8% alpha, panel hover washes and hairlines |
| mauve    | `#cba6f7` | **The accent**: focus, active, selection, borders          |

Mauve is the only accent. It marks what is focused, selected or active: the
current workspace, fuzzel's prompt, the lock field, the panel's slider. Don't introduce a second accent for the same job.

Other Mocha colours have fixed meanings; reuse them, don't reassign them:

| Colour   | Means                                                            |
|----------|------------------------------------------------------------------|
| red      | Critical, failure (offline network, wrong password)              |
| peach    | Needs attention: urgent workspace, an urgent notification's title, caps lock, a mode/submap; also the power button |
| yellow   | Warning (CPU/memory above threshold); also brightness            |
| green    | Healthy / connected (memory, VPN)                                |
| blue     | Confirmed / checking (lock field check); also CPU                |
| lavender | The clock                                                        |
| teal     | Temperature                                                      |
| sky      | Network                                                          |
| pink     | Notifications (the bell, its panel); dimmed to 60% when none are new |

Each waybar module has one identity colour (the table above, sound is mauve).
A new module picks an unused Mocha colour and keeps it everywhere it appears,
its panel included (the sound panel is mauve, the brightness panel yellow,
the notification panel pink).

The terminal's 16 ANSI colours, cursor and selection are the upstream
Catppuccin Mocha terminal theme as-is (`alacritty.toml`): programs pick those
colours, so these roles don't apply inside the terminal.

Where the colours come from, per tool: `hypr/mocha.lua` (hex without `#`, use
with `rgba()`), `@define-color` at the top of `waybar/style.css`, `waybar/hyprland.css` and of the CSS
in `waybar/scripts/control.py`, `$vars` in `hyprlock.conf`, literal hex in
fuzzel/mako/alacritty. Use the tool's own mechanism; add a missing name to the
list rather than inlining a hex in a rule.

## Type

**JetBrainsMono Nerd Font** for everything: bar, panels, launcher, notices,
lock screen, terminal, Hyprland's groupbar. No second family.

| Where                         | Size        | Weight              |
|-------------------------------|-------------|---------------------|
| Lock screen clock / date      | 96 / 18     | Bold / Regular      |
| Bar, panels                   | 13px        | Regular; titles Bold |
| Launcher, terminal            | 12pt        | Regular             |
| Notifications, groupbar       | 11          | Regular             |
| Hints and section labels      | 11px        | Regular / Bold      |

Bold marks a title or the current thing (clock, focused workspace, a panel's
heading), not emphasis inside a sentence. Sentence case everywhere ("Sound
settings", not "SOUND SETTINGS" or "Sound Settings").

Icons are Nerd Font glyphs, preferably the Material Design set (`󰕾 󰃠 󰍛 󰥔`),
followed by **two spaces** before text (`󰻠  12%`). App icons: Papirus-Dark.
A value that changes shows a glyph that changes with it (speaker waves, sun
size), and a muted or off state gets its own glyph plus subtext0 (like an
inactive workspace).

## Glass

Surfaces are semi-transparent base, and the compositor blurs what is behind
them (`decoration.blur` and `hl.layer_rule` in `hyprland.lua`, `layer_effects`
in `swayfx.conf`). Opacity rises with how much you read or type in a surface:

| Surface                       | base alpha |
|-------------------------------|-----------|
| Bar                           | 0.45 on Hyprland; 1 (solid) on sway, see The bar |
| Terminal                      | 0.80      |
| Bar panels (`control.py`), launcher (fuzzel), notification popups (mako) | 0.82 |
| Tooltips (mantle)             | 0.92      |
| Lock field                    | surface0 at ~0.67 |

A new layer surface needs a `namespace`, and that namespace must be added to
the blur `layer_rule` in `hyprland.lua` and get a `layer_effects` block in
`swayfx.conf`, or it renders as flat translucent colour.

## Shape

Corner radius grows with the size of the thing:

| Radius | Used for                                                     |
|--------|--------------------------------------------------------------|
| 3      | Slider troughs                                               |
| 6      | Groupbar tabs, tray badges                                   |
| 8      | Panel buttons and chips, the tray capsule, selected rows     |
| 10     | Windows, tooltips                                            |
| 14     | Bar panels, launcher, notification popups, the lock field    |

Edges:

- **Windows have no border.** Focus is shown by the shadow: only the focused
  window casts one (black at ~20%, range 28).
- **Glass panels** (bar panels, the launcher, notification popups) have a
  1px hairline of text at 8% alpha, never a coloured border. A selected row
  in them is a text wash (12%) with 8px corners, not a filled colour.
- **State shows in text colour, not in borders.** A notification's urgency
  is its title's colour, in the popup and in the bell panel alike: low
  subtext0, normal text, high peach; the body is subtext0.
- The lock field is the one surface with a coloured border (2px mauve): it
  is the only thing on screen and waits for typing.
- **Scrollbars in panels** are a 4px pill of text at 20% (35% hovered, 50%
  dragged) with 2px corners, no track, border or ring, 4px from the content.
  The GTK theme (Breeze) draws a border line, an inset ring that turns blue
  on hover, and extra padding, so reset every box property, not only colour.

## The bar

Each compositor has its own bar, and the two may differ. Hyprland's is
`waybar/hyprland.jsonc` + `hyprland.css`. Sway's is the default
`config.jsonc` + `style.css` (sway starts plain `waybar` and can't pass it a
path) and is the more minimal one: a solid base strip, not see-through, with no blur
or shadow (no `layer_effects "waybar"` block in `swayfx.conf`).
A change asked for while in sway goes to the sway pair only; don't copy it
into the Hyprland files unless asked. The rules below hold for both until the
sway bar drops one; note it here when it does.

The bar has **no backgrounds on its items**: each is just its colour on the
glass. The only box is the tray capsule, which shows the drawer is open.
State is shown by **one indicator, a 2px line under an item**, 16px wide and
centred, in the item's own colour:

- The focused workspace is mauve and bold with its line drawn; an urgent one
  is peach with its line; the rest are subtext0 (like the window title),
  text on hover.
- Every clickable item (workspaces, clock, brightness, sound, network, VPN,
  tray arrow, notifications, power) grows its line from the centre on hover.
  Items you can't click (CPU, memory, temperature, window title) have no
  hover at all.
  A new custom module's hover rule must match through its parent,
  `:hover > #custom-name`: waybar 0.16 never marks a custom module's label
  as hovered, so `#custom-name:hover` silently does nothing.
- A mode or submap (resize) is peach and bold text, not a capsule.

The line is a one-colour `linear-gradient(currentColor, currentColor)`
background-image, so its width can animate; it is not a gradient in the
sense of the Colour rules.

## Space and placement

- Window gaps: 4 inside, 8 to the screen edge.
- Bar: 34px tall, items padded `0 10px` with a 4px vertical margin.
- Panels: 14px × 16px padding, 6px between rows, about 300px wide.
- Things opened from the bar appear **under it, anchored top-right, 6px in**
  (power menu, sound/brightness/notification panels). Notification popups:
  top-right, 10px. On swayfx they stack touching, split by their hairline,
  with the 10px as mako's `--outer-margin`: swayfx blurs mako's whole
  surface, transparent margins included, so nothing transparent may sit
  inside it. Notification popups cast no shadow (on swayfx it flashes as a
  dark box whenever mako resizes its surface).
  The launcher on its own: centred.
- A popup closes when you click its bar button again, press Esc, or click
  anything else. Opening another popup replaces it.

## Motion

Short and soft, nothing bouncy. One curve everywhere: `smooth`, cubic-bezier
`(0.25, 1, 0.5, 1)`. Windows pop in from 90%, workspaces slide-fade 15%,
layers fade. On the bar, hover grows the indicator line over 0.25s (see The
bar). In panels and menus, hover is a background wash of text at 8% (14% when
pressed) over 0.15–0.2s. Never a size jump. No animation that runs on its own.

## Writing on screen

Name things by what they do for the user ("Sound settings", "Power menu"),
in sentence case, with no trailing punctuation on labels. Values are plain:
`45%`, `muted`, `no device`. A tooltip says what the thing is and how to use it
in one or two short lines (`Monitor over DDC/CI: 56%\nScroll to change`).

## Config files

- Open each config with one line naming it and the theme:
  `# mako — Catppuccin Mocha.`
- Comments say why, not what (`-- No borders: the focused window is marked by
  its shadow instead.`).
- Hyprland and sway stay in step: the same tool, keys and look on both unless
  a compositor can't do it; note the difference where it lives. The bar is
  the exception: each compositor has its own (see The bar).
- Before adding a dependency, prefer what is already installed (GTK 3 +
  gtk-layer-shell + Python for custom panels, fuzzel for pick-from-a-list
  menus).

## Checking a change

Open what you changed and take a screenshot (`grim`, crop the area) and
compare it against the bar and an existing popup: same font, same accent,
same radius tier, blur behind it, nothing brighter or louder than the rest.
